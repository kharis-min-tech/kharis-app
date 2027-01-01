import 'package:dio/dio.dart';

import 'package:kharis_app/core/constants/api_config.dart';
import 'package:kharis_app/core/constants/bible_books.dart';
import 'package:kharis_app/features/home/data/bible_repository.dart';

/// How a chapter is read aloud: by a cast with music, or by one reader.
enum BibleAudioStyle { drama, plain }

/// A chapter read aloud, with where each verse starts.
class BibleAudio {
  const BibleAudio({
    required this.url,
    required this.style,
    required this.styles,
    required this.verseStarts,
    this.copyright,
  });

  /// Signed and short-lived: fetched for each listen, never kept.
  final String url;
  final BibleAudioStyle style;

  /// The styles this chapter comes in.
  final List<BibleAudioStyle> styles;

  /// Verse and where it starts, in order; empty when the timing is unknown.
  final List<({int verse, Duration start})> verseStarts;
  final String? copyright;

  /// The verse being read at [position]; null before the first.
  int? verseAt(Duration position) {
    int? verse;
    for (final v in verseStarts) {
      if (v.start > position) break;
      verse = v.verse;
    }
    return verse;
  }
}

/// One film clip of a Gospel chapter.
class BibleFilm {
  const BibleFilm({
    required this.verseStart,
    required this.verseEnd,
    required this.playlist,
    this.thumbnail,
    this.copyright,
  });

  final int verseStart;
  final int verseEnd;
  final Uri playlist;
  final String? thumbnail;
  final String? copyright;
}

/// Bible text, audio and Gospel films from Bible Brain, through the Kharis API.
/// The Bible Brain key stays on the server.
class KharisBibleApi {
  KharisBibleApi({required this._dio, String baseUrl = AppURL.baseUrl})
    : _base = Uri.parse(baseUrl).resolve('bible/');

  final Dio _dio;
  final Uri _base;

  /// The Ga New Testament is not on our YouVersion key, so it has an id of
  /// our own, outside YouVersion's range.
  static const gaBibleId = 1000001;

  /// The versions whose text comes from here, by YouVersion id. The app names
  /// every version by its YouVersion id, so a saved choice survives a change
  /// of source.
  static const _textCodes = <int, String>{
    1: 'KJV',
    59: 'ESV',
    114: 'NKJV',
    116: 'NLT',
    gaBibleId: 'GA',
  };

  /// The versions read from YouVersion whose audio or films come from here.
  static const _mediaCodes = <int, String>{
    111: 'NIV',
    3034: 'BSB',
    206: 'WEB',
    110: 'NIRV',
    1631: 'AKUAPEM',
    2094: 'ASANTE',
    1613: 'EWE',
    911: 'YORUBA',
    1624: 'IGBO',
    1614: 'HAUSA',
  };

  static const codes = <int, String>{..._textCodes, ..._mediaCodes};

  /// Whether the text of [bibleId] comes from here.
  static bool serves(int bibleId) => _textCodes.containsKey(bibleId);

  Future<Object?> _get(String path) async {
    final response = await _dio.get<Map<String, dynamic>>(
      _base.resolve(path).toString(),
    );
    return response.data?['data'];
  }

  Future<Map<String, dynamic>> _getMap(String path) async =>
      (await _get(path) as Map?)?.cast<String, dynamic>() ?? const {};

  static List<Map<String, dynamic>> _maps(Object? list) =>
      (list as List? ?? const []).cast<Map<String, dynamic>>();

  /// Every version here. Those the app reads from YouVersion are listed for
  /// their audio and films only.
  Future<List<BibleVersion>> getVersions() async {
    final ids = {for (final e in codes.entries) e.value: e.key};
    return [
      for (final v in _maps(await _get('versions')))
        if (ids[v['code']] case final id?)
          BibleVersion(
            id: id,
            abbreviation: v['code'] as String,
            title: v['title'] as String? ?? '',
            group: id == gaBibleId
                ? BibleVersionGroup.ga
                : BibleVersionGroup.of('en', id),
            audio: {
              for (final testaments in (v['audio'] as Map? ?? const {}).values)
                for (final t in testaments as List)
                  t == 'OT' ? Testament.old : Testament.newTestament,
            },
            hasFilms: v['video'] == true,
          ),
    ];
  }

  Future<List<BibleBook>> getBooks(int bibleId) async {
    final canon = {for (final b in kCanonBooks) b.usfm: b};
    return [
      for (final b in _maps(await _get('${codes[bibleId]}/books')))
        if (canon[b['usfm']] case final book?)
          BibleBook(
            usfm: book.usfm,
            title: book.name,
            testament: book.testament,
            chapters: (b['chapters'] as List).cast<int>(),
            verseCounts: {
              for (final c in b['verseCounts'] as List? ?? const [])
                (c as List)[0] as int: c[1] as int,
            },
          ),
    ];
  }

  /// A whole chapter by USFM id, for example `PSA.23`.
  Future<BiblePassage> getChapter(String usfmId, int bibleId) async {
    final code = codes[bibleId]!;
    final data = await _getMap('$code/${usfmId.replaceFirst('.', '/')}');
    return BiblePassage(
      reference: usfmId,
      bibleAbbreviation: code,
      copyright: data['copyright'] as String?,
      blocks: [
        for (final b in _maps(data['blocks']))
          PassageBlock(
            styleClass: b['style'] as String,
            segments: [
              for (final s in _maps(b['segments']))
                PassageSegment(
                  verse: s['verse'] as int?,
                  text: s['text'] as String,
                  notes: (s['notes'] as List? ?? const []).cast<String>(),
                ),
            ],
          ),
      ],
    );
  }

  Future<BibleAudio> getAudio(
    BibleLocation chapter,
    int bibleId,
    BibleAudioStyle style,
  ) async {
    final data = await _getMap(
      '${codes[bibleId]}/${chapter.usfm}/${chapter.chapter}/audio'
      '?style=${style.name}',
    );
    return BibleAudio(
      url: data['url'] as String,
      style: BibleAudioStyle.values.byName(data['style'] as String),
      styles: [
        for (final s in data['styles'] as List)
          BibleAudioStyle.values.byName(s as String),
      ],
      verseStarts: [
        for (final v in _maps(data['verses']))
          (
            verse: v['verse'] as int,
            start: Duration(milliseconds: ((v['start'] as num) * 1000).round()),
          ),
      ],
      copyright: data['copyright'] as String?,
    );
  }

  Future<List<BibleFilm>> getFilms(BibleLocation chapter, int bibleId) async {
    final data = await _getMap(
      '${codes[bibleId]}/${chapter.usfm}/${chapter.chapter}/videos',
    );
    return [
      for (final v in _maps(data['videos']))
        BibleFilm(
          verseStart: v['verseStart'] as int,
          verseEnd: v['verseEnd'] as int,
          playlist: _base.resolve(v['playlist'] as String),
          thumbnail: v['thumbnail'] as String?,
          copyright: data['copyright'] as String?,
        ),
    ];
  }
}
