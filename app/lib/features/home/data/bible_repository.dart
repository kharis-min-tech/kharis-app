import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:kharis_app/core/constants/bible_books.dart';
import 'package:kharis_app/features/home/data/kharis_bible_api.dart';
import 'package:kharis_app/features/home/data/youversion_cache.dart';

/// Fetches Bible passage text and version metadata. The YouVersion Platform
/// API serves most versions; the Kharis API ([KharisBibleApi]) serves KJV,
/// ESV, NKJV, NLT and Ga, and the audio and films of the rest.
///
/// The YouVersion key is injected at build time via --dart-define (never committed):
///   flutter build web --dart-define-from-file=env.json
class BibleRepository {
  /// [appKey] defaults to the build-time `YOUVERSION_API_KEY` define.
  BibleRepository({Dio? dio, String? appKey})
    : _dio = dio ?? (Dio(_dioOptions)..interceptors.add(YouVersionCache())),
      _key = appKey ?? _appKey;

  /// Bounds every request so a stalled connection ends in the reader's
  /// error view with Retry instead of a spinner that never resolves.
  static final BaseOptions _dioOptions = BaseOptions(
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 20),
  );

  static const _base = 'https://api.youversion.com/v1';
  static const _appKey = String.fromEnvironment('YOUVERSION_API_KEY');

  final String _key;

  /// NIV 2011 - the default reading translation.
  static const defaultBibleId = 111;
  static const defaultBibleAbbreviation = 'NIV';

  /// The church's own list of translations (28 Dec 2026), by YouVersion id.
  /// AMPC, MSG and RSV are licensed to neither source; they appear on their
  /// own once YouVersion licenses them.
  static const churchBibleIds = <int>{
    111, // NIV 2011
    12, // ASV
    1588, // AMP
    2692, // NASB 2020
    1, // KJV
    59, // ESV
    114, // NKJV
    116, // NLT
    8, // AMPC
    97, // MSG
    2020, // RSV
  };

  /// Every translation the app may offer. Only versions our keys license are
  /// here. Left out on purpose: the Catholic Public Domain (42) and Orthodox
  /// Jewish (130) versions number psalms and chapters differently, so daily
  /// readings and saved verses would open the wrong place; the Contemporary
  /// English Version needs written permission from its publisher.
  static const approvedBibleIds = <int>{
    ...churchBibleIds,
    3034, // Berean Standard
    206, // World English
    110, // NIrV
    113, // NIV, British spelling
    100, // NASB 1995
    1849, // The Passion Translation (part of the Old Testament)
    2079, // EasyEnglish
    1932, // Free Bible Version
    2660, // Literal Standard
    2163, // Geneva
    1209, // World Messianic
    1207, // World Messianic, British spelling
    2530, // Plain English (parts)
    3427, // Text-Critical English New Testament
    2094, // Asante Twi
    1631, // Akuapem Twi
    KharisBibleApi.gaBibleId, // Ga New Testament
    1613, // Ewe
    911, // Yoruba
    1624, // Igbo
    1614, // Hausa
  };

  /// The YouVersion languages on offer.
  static const _languages = ['en', 'ak', 'ee', 'yo', 'ig', 'ha'];

  final Dio _dio;
  late final KharisBibleApi _kharis = KharisBibleApi(dio: _dio);

  final _passageCache = <String, BiblePassage>{};
  final _booksCache = <int, List<BibleBook>>{};
  final _notices = <int, String>{};
  List<BibleVersion>? _biblesCache;

  /// Whether the last list lacked something because a source did not answer,
  /// so it is worth asking again.
  bool get versionsIncomplete => _versionsIncomplete;
  bool _versionsIncomplete = false;

  Options get _options {
    if (_key.isEmpty) {
      throw StateError(
        'YOUVERSION_API_KEY missing. Build with '
        '--dart-define-from-file=env.json (see env.example.json).',
      );
    }
    return Options(
      headers: {'x-yvp-app-key': _key, 'Accept': 'application/json'},
    );
  }

  /// Lists the approved Bible versions our keys license: English first, then
  /// the other languages, each with the audio and films the Kharis API has.
  /// Only the English list must load; while another source does not answer,
  /// the rest are still offered.
  Future<List<BibleVersion>> getBibles() async {
    if (_biblesCache != null) return _biblesCache!;
    Future<List<BibleVersion>?> orNull(Future<List<BibleVersion>> list) =>
        list.then<List<BibleVersion>?>((v) => v, onError: (Object _) => null);

    final kharisRequest = orNull(_kharis.getVersions());
    final otherRequests = [
      for (final tag in _languages)
        if (tag != 'en') orNull(_youVersionBibles(tag)),
    ];
    final english = await _youVersionBibles('en');
    // An empty answer (an error-shaped 200) is a failure, not a fact to keep
    // for the session: Retry must ask again.
    if (english.isEmpty) throw StateError('No Bible versions returned');
    final others = await Future.wait(otherRequests);
    final kharis = await kharisRequest;

    final media = {for (final v in kharis ?? const <BibleVersion>[]) v.id: v};
    final found = [
      for (final v in [...english, for (final list in others) ...?list])
        if (!KharisBibleApi.serves(v.id)) v.withMediaOf(media[v.id]),
      for (final v in media.values)
        if (KharisBibleApi.serves(v.id)) v,
    ];
    final versions = [
      for (final group in BibleVersionGroup.values)
        for (final v in found)
          if (v.group == group && approvedBibleIds.contains(v.id)) v,
    ];
    _versionsIncomplete = kharis == null || others.contains(null);
    if (!_versionsIncomplete) _biblesCache = versions;
    return versions;
  }

  /// The versions of one language YouVersion licenses to our key.
  Future<List<BibleVersion>> _youVersionBibles(String tag) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '$_base/bibles',
      queryParameters: {'language_ranges[]': tag, 'page_size': 99},
      options: _options,
    );
    return [
      for (final b
          in (response.data?['data'] as List? ?? const [])
              .cast<Map<String, dynamic>>())
        BibleVersion(
          id: (b['id'] as num).toInt(),
          abbreviation:
              (b['localized_abbreviation'] ?? b['abbreviation'] ?? '?')
                  as String,
          title: (b['localized_title'] ?? b['title'] ?? '') as String,
          group: BibleVersionGroup.of(tag, (b['id'] as num).toInt()),
        ),
    ];
  }

  /// The copyright notice of a YouVersion version, which its publishers
  /// require beside the text; passages do not carry it. Null when it did not
  /// load, so the next chapter asks again.
  Future<String?> _notice(int bibleId) async {
    final known = _notices[bibleId];
    if (known != null) return known;
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '$_base/bibles/$bibleId',
        options: _options,
      );
      return _notices[bibleId] = (response.data?['copyright'] as String? ?? '')
          .trim();
    } on Object {
      return null;
    }
  }

  /// Books of [bibleId] that belong to the 66-book Protestant canon, in
  /// canonical order, with each book's chapters and verse counts. Versions
  /// differ (NT-only, partial OT), so navigation and reference search use
  /// this rather than a fixed table. Books outside the canon (deuterocanon,
  /// apocrypha) are dropped: the app never shows them.
  Future<List<BibleBook>> getBooks(int bibleId) async {
    final cached = _booksCache[bibleId];
    if (cached != null) return cached;
    if (KharisBibleApi.serves(bibleId)) {
      final books = await _withRetry(() => _kharis.getBooks(bibleId));
      if (books.isEmpty) throw StateError('No books for Bible $bibleId');
      return _booksCache[bibleId] = books;
    }

    final response = await _withRetry(
      () => _dio.get<Map<String, dynamic>>(
        '$_base/bibles/$bibleId/books',
        options: _options,
      ),
    );
    final data = (response.data?['data'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    final books = <BibleBook>[];
    for (final b in data) {
      final canon = _canonByUsfm[b['id']];
      if (canon == null) continue;
      final chapters = <int>[];
      final verseCounts = <int, int>{};
      for (final c
          in (b['chapters'] as List? ?? const [])
              .cast<Map<String, dynamic>>()) {
        // Skips non-numeric ids such as Psalm 151's "1_1".
        final number = int.tryParse('${c['id']}');
        if (number == null) continue;
        chapters.add(number);
        var lastVerse = 0;
        for (final v
            in (c['verses'] as List? ?? const [])
                .cast<Map<String, dynamic>>()) {
          final n = int.tryParse('${v['id']}');
          if (n != null && n > lastVerse) lastVerse = n;
        }
        if (lastVerse > 0) verseCounts[number] = lastVerse;
      }
      if (chapters.isEmpty) continue;
      books.add(
        BibleBook(
          usfm: canon.book.usfm,
          title: (b['title'] ?? canon.book.name) as String,
          testament: canon.book.testament,
          chapters: chapters,
          verseCounts: verseCounts,
        ),
      );
    }
    books.sort(
      (a, b) =>
          _canonByUsfm[a.usfm]!.order.compareTo(_canonByUsfm[b.usfm]!.order),
    );
    if (books.isEmpty) throw StateError('No books for Bible $bibleId');
    return _booksCache[bibleId] = books;
  }

  /// Fetches a chapter by USFM id, e.g. 'PSA.23', parsed into structured
  /// blocks with verse numbers.
  Future<BiblePassage> getPassage(
    String usfmId, {
    int bibleId = defaultBibleId,
    String abbreviation = defaultBibleAbbreviation,
  }) async {
    final cacheKey = '$bibleId/$usfmId';
    final cached = _passageCache[cacheKey];
    if (cached != null) return cached;
    if (KharisBibleApi.serves(bibleId)) {
      final chapter = await _withRetry(
        () => _kharis.getChapter(usfmId, bibleId),
      );
      if (chapter.blocks.isEmpty) {
        throw StateError('Empty passage content for $usfmId');
      }
      return _passageCache[cacheKey] = chapter;
    }

    final noticeRequest = _notice(bibleId);
    final response = await _withRetry(
      () => _dio.get<Map<String, dynamic>>(
        '$_base/bibles/$bibleId/passages/$usfmId',
        queryParameters: {
          'format': 'html',
          'include_headings': 'true',
          'include_notes': 'true',
        },
        options: _options,
      ),
    );

    final data = response.data ?? const {};
    final blocks = _parseHtml(data['content'] as String? ?? '');
    if (blocks.isEmpty) {
      throw StateError('Empty passage content for $usfmId');
    }
    final notice = await noticeRequest;
    final passage = BiblePassage(
      reference: data['reference'] as String? ?? usfmId,
      blocks: blocks,
      copyright: notice,
      bibleAbbreviation: abbreviation,
    );
    if (notice != null) _passageCache[cacheKey] = passage;
    return passage;
  }

  /// One retry, after a short pause, for failures that never reached the
  /// server (dropped connection, DNS blip, timeout). A real answer such as a
  /// 404 for a chapter that does not exist is returned to the caller at once.
  static Future<T> _withRetry<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on DioException catch (e) {
      if (e.response != null) rethrow;
      await Future<void>.delayed(retryDelay);
      return request();
    }
  }

  /// Pause before the single transient retry. Tests shorten it.
  @visibleForTesting
  static Duration retryDelay = const Duration(milliseconds: 800);

  // ── Audio and film ──────────────────────────────────────────────────────────

  /// [chapter] read aloud. Not cached: its link expires.
  Future<BibleAudio> getAudio(
    BibleLocation chapter, {
    required int bibleId,
    required BibleAudioStyle style,
  }) => _withRetry(() => _kharis.getAudio(chapter, bibleId, style));

  /// The film clips of [chapter], in verse order. Not cached, as above.
  Future<List<BibleFilm>> getFilms(
    BibleLocation chapter, {
    required int bibleId,
  }) => _withRetry(() => _kharis.getFilms(chapter, bibleId));

  // ── HTML parsing ────────────────────────────────────────────────────────────
  //
  // The platform returns regular markup:
  //   <div class="q1"><span class="yv-v" v="1"></span>
  //   <span class="yv-vlbl">1</span>The Lord is my shepherd...</div>
  // Block classes: p/m prose, q1..q3 poetry indents, d superscription,
  // s/s1/s2 headings. Verse labels arrive as yv-vlbl spans.

  static final _blockRe = RegExp(
    r'<div class="([^"]*)">(.*?)</div>',
    dotAll: true,
  );
  static final _verseLabelRe = RegExp(r'<span class="yv-vlbl">(\d+)</span>');
  static final _tagRe = RegExp(r'<[^>]+>');

  List<PassageBlock> _parseHtml(String html) {
    final blocks = <PassageBlock>[];
    for (final m in _blockRe.allMatches(html)) {
      final cls = m.group(1) ?? '';
      final body = m.group(2) ?? '';
      final segments = <PassageSegment>[];

      // Footnotes come inline as nested spans; lift them out first so they
      // neither leak into the verse text nor end its block early.
      final (body: text, :notes) = _liftNotes(body);
      var cursor = 0;
      int? pendingVerse;
      void add(String fragment) {
        final noteIds = [
          for (final n in _noteMarkRe.allMatches(fragment)) int.parse(n[1]!),
        ];
        final clean = _clean(fragment.replaceAll(_noteMarkRe, ''));
        if (clean.isEmpty && noteIds.isEmpty && pendingVerse == null) return;
        if (clean.isEmpty &&
            noteIds.isNotEmpty &&
            segments.isNotEmpty &&
            pendingVerse == null) {
          final last = segments.removeLast();
          segments.add(last.withNotes([for (final i in noteIds) notes[i]]));
          return;
        }
        segments.add(
          PassageSegment(
            verse: pendingVerse,
            text: clean,
            notes: [for (final i in noteIds) notes[i]],
          ),
        );
        pendingVerse = null;
      }

      for (final v in _verseLabelRe.allMatches(text)) {
        final before = text.substring(cursor, v.start);
        if (_clean(before.replaceAll(_noteMarkRe, '')).isNotEmpty ||
            _noteMarkRe.hasMatch(before)) {
          add(before);
        }
        pendingVerse = int.tryParse(v.group(1) ?? '');
        cursor = v.end;
      }
      final tail = text.substring(cursor);
      if (_clean(tail.replaceAll(_noteMarkRe, '')).isNotEmpty ||
          _noteMarkRe.hasMatch(tail) ||
          pendingVerse != null) {
        add(tail);
      }

      if (segments.isEmpty) continue;
      blocks.add(
        PassageBlock(styleClass: cls.split(' ').first, segments: segments),
      );
    }
    return blocks;
  }

  static final _noteMarkRe = RegExp('\u0001(\\d+)\u0002');
  static final _noteOpenRe = RegExp(r'<span class="yv-n[^"]*">');
  static final _spanRe = RegExp(r'<(/?)span\b[^>]*>');
  static final _noteLabelRe = RegExp(r'<span class="fr">.*?</span>');

  /// Replaces each footnote span with a marker and returns the notes' text
  /// ("Or *in Christ Jesus, who do not walk…*"), its own "8:1" label dropped.
  static ({String body, List<String> notes}) _liftNotes(String html) {
    final notes = <String>[];
    final out = StringBuffer();
    var at = 0;
    for (;;) {
      final open = _noteOpenRe.firstMatch(html.substring(at));
      if (open == null) break;
      final start = at + open.start;
      var depth = 0;
      var end = html.length;
      for (final t in _spanRe.allMatches(html, start)) {
        depth += t[1] == '/' ? -1 : 1;
        if (depth == 0) {
          end = t.end;
          break;
        }
      }
      out.write(html.substring(at, start));
      final note = _cleanStatic(
        html.substring(start, end).replaceAll(_noteLabelRe, ''),
      );
      if (note.isNotEmpty) {
        out.write('\u0001${notes.length}\u0002');
        notes.add(note);
      }
      at = end;
    }
    out.write(html.substring(at));
    return (body: out.toString(), notes: notes);
  }

  static String _cleanStatic(String fragment) => fragment
      .replaceAll(_tagRe, '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  String _clean(String fragment) => fragment
      .replaceAll(_tagRe, '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

// ── Models ─────────────────────────────────────────────────────────────────────

class BibleVersion {
  const BibleVersion({
    required this.id,
    required this.abbreviation,
    required this.title,
    this.group = BibleVersionGroup.english,
    this.audio = const {},
    this.hasFilms = false,
  });

  final int id;
  final String abbreviation;
  final String title;

  /// Where the translation switcher lists it.
  final BibleVersionGroup group;

  /// The testaments that can be listened to.
  final Set<Testament> audio;

  /// Whether the Gospels have films.
  final bool hasFilms;

  /// This version with the audio and films of [media], the same translation
  /// as the Kharis API lists it.
  BibleVersion withMediaOf(BibleVersion? media) => media == null
      ? this
      : BibleVersion(
          id: id,
          abbreviation: abbreviation,
          title: title,
          group: group,
          audio: media.audio,
          hasFilms: media.hasFilms,
        );
}

/// The translation switcher's sections, in the order shown.
enum BibleVersionGroup {
  english('English'),
  moreEnglish('More English'),
  twi('Twi'),
  ga('Ga'),
  ewe('Ewe'),
  yoruba('Yoruba'),
  igbo('Igbo'),
  hausa('Hausa');

  const BibleVersionGroup(this.label);

  final String label;

  /// The section of Bible [id] in the language tagged [tag].
  static BibleVersionGroup of(String tag, int id) => switch (tag) {
    'ak' => twi,
    'ee' => ewe,
    'yo' => yoruba,
    'ig' => igbo,
    'ha' => hausa,
    _ => BibleRepository.churchBibleIds.contains(id) ? english : moreEnglish,
  };
}

class BiblePassage {
  const BiblePassage({
    required this.reference,
    required this.blocks,
    required this.bibleAbbreviation,
    this.copyright,
  });

  final String reference;
  final List<PassageBlock> blocks;
  final String bibleAbbreviation;
  final String? copyright;
}

class PassageBlock {
  const PassageBlock({required this.styleClass, required this.segments});

  /// USFM-style block class: p, m, q1, q2, q3, d, s, s1, s2...
  final String styleClass;
  final List<PassageSegment> segments;

  bool get isHeading => styleClass.startsWith('s');
  bool get isSuperscription => styleClass == 'd';
  int get poetryIndent => switch (styleClass) {
    'q2' => 1,
    'q3' => 2,
    _ => 0,
  };
}

class PassageSegment {
  const PassageSegment({required this.text, this.verse, this.notes = const []});

  final int? verse;
  final String text;

  /// The translation's own footnotes at the end of this text, from the API.
  final List<String> notes;

  PassageSegment withNotes(List<String> more) =>
      PassageSegment(text: text, verse: verse, notes: [...notes, ...more]);
}

/// A book as one Bible version has it.
class BibleBook {
  const BibleBook({
    required this.usfm,
    required this.title,
    required this.testament,
    required this.chapters,
    this.verseCounts = const {},
  });

  /// The bundled canon entry, used when the version's own list is unreachable.
  BibleBook.canon(CanonBook book)
    : usfm = book.usfm,
      title = book.name,
      testament = book.testament,
      chapters = [for (var c = 1; c <= book.chapters; c++) c],
      verseCounts = const {};

  final String usfm;
  final String title;
  final Testament testament;

  /// Chapter numbers in order (1..n for every known version).
  final List<int> chapters;

  /// Last verse per chapter; empty when unknown (bundled fallback).
  final Map<int, int> verseCounts;

  bool hasChapter(int chapter) => chapters.contains(chapter);
}

/// A place in the Bible: a chapter, optionally a verse or verse range to
/// scroll to and highlight.
@immutable
class BibleLocation {
  const BibleLocation(
    this.usfm,
    this.chapter, {
    this.verseStart,
    this.verseEnd,
  });

  final String usfm;
  final int chapter;
  final int? verseStart;

  /// Last highlighted verse; equals [verseStart] for a single verse.
  final int? verseEnd;

  /// Chapter passage id for the passages endpoint, e.g. `JHN.3`.
  String get passageId => '$usfm.$chapter';

  bool sameChapter(BibleLocation other) =>
      usfm == other.usfm && chapter == other.chapter;

  /// The chapter itself, without a verse selection.
  BibleLocation get wholeChapter => BibleLocation(usfm, chapter);

  @override
  bool operator ==(Object other) =>
      other is BibleLocation &&
      other.usfm == usfm &&
      other.chapter == chapter &&
      other.verseStart == verseStart &&
      other.verseEnd == verseEnd;

  @override
  int get hashCode => Object.hash(usfm, chapter, verseStart, verseEnd);

  @override
  String toString() => verseStart == null
      ? passageId
      : '$passageId.$verseStart${verseEnd != verseStart ? '-$verseEnd' : ''}';
}

/// The books of one version, plus chapter-to-chapter navigation.
class BibleIndex {
  const BibleIndex(this.books, {this.isFallback = false});

  /// The bundled 66-book canon, for when the version's list cannot load.
  factory BibleIndex.bundled() => BibleIndex([
    for (final b in kCanonBooks) BibleBook.canon(b),
  ], isFallback: true);

  final List<BibleBook> books;

  /// True when built from the bundled table rather than the API.
  final bool isFallback;

  BibleBook? book(String usfm) {
    for (final b in books) {
      if (b.usfm == usfm) return b;
    }
    return null;
  }

  /// Human label, e.g. "John 3", "John 3:16" or "1 Corinthians 13:4-7".
  String label(BibleLocation at) {
    final name =
        book(at.usfm)?.title ??
        kCanonBooks
            .where((b) => b.usfm == at.usfm)
            .map((b) => b.name)
            .firstOrNull ??
        at.usfm;
    final start = at.verseStart;
    if (start == null) return '$name ${at.chapter}';
    final end = at.verseEnd;
    return end == null || end == start
        ? '$name ${at.chapter}:$start'
        : '$name ${at.chapter}:$start-$end';
  }

  /// The chapter after [at], continuing into the next book; null at the end
  /// of the Bible or when [at] is not in this version.
  BibleLocation? next(BibleLocation at) => _step(at, 1);

  /// The chapter before [at], continuing into the previous book; null at the
  /// start of the Bible or when [at] is not in this version.
  BibleLocation? previous(BibleLocation at) => _step(at, -1);

  BibleLocation? _step(BibleLocation at, int delta) {
    final bookIndex = books.indexWhere((b) => b.usfm == at.usfm);
    if (bookIndex < 0) return null;
    final chapters = books[bookIndex].chapters;
    final chapterIndex = chapters.indexOf(at.chapter);
    if (chapterIndex < 0) return null;
    final target = chapterIndex + delta;
    if (target >= 0 && target < chapters.length) {
      return BibleLocation(at.usfm, chapters[target]);
    }
    final otherIndex = bookIndex + delta;
    if (otherIndex < 0 || otherIndex >= books.length) return null;
    final other = books[otherIndex];
    return BibleLocation(
      other.usfm,
      delta > 0 ? other.chapters.first : other.chapters.last,
    );
  }
}

/// The 66-book canon by USFM id, with each book's canonical position.
final Map<String, ({int order, CanonBook book})> _canonByUsfm = {
  for (final (i, b) in kCanonBooks.indexed) b.usfm: (order: i, book: b),
};
