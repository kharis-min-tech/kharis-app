import 'package:kharis_app/core/utils/sermon_categorizer.dart';
import 'package:kharis_app/features/notes/data/note_timeline_key.dart';
import 'package:kharis_app/shared/models/sermon.dart';

/// Most messages the player's "You might also like" offers. Few and close
/// beats many: the list is never padded to reach it.
const int kRelatedMessagesLimit = 3;

/// Kharis messages to suggest after [current], drawn only from [library]
/// (the app's own catalogue; nothing is searched for elsewhere).
///
/// In order, until [limit]:
/// 1. messages preached from the same Bible chapter;
/// 2. messages on the same theme.
///
/// Within each, those sharing most title words come first, then those the
/// Kharis sermon site lists as related ([Sermon.relatedIds]), then those
/// preached nearest in time. The site's list only breaks ties: most of it
/// is simply its newest messages, whatever they are about.
///
/// One message per series, and on theme alone its first part not finished:
/// nobody wants to start at Part 5.
///
/// The rest of [current]'s series is not suggested: see [nextInSeries].
/// Messages [skip] accepts (finished ones, say) are left out.
///
/// Every variant of [current] in the library (API mp3, `yt_` CMS doc)
/// contributes: a CMS copy without a series or site picks still gets its
/// API twin's. Each suggestion appears once, whichever variants the library
/// holds of it, and never [current] itself or a variant of it. Shorts and
/// entries with nothing to play are skipped.
List<Sermon> relatedMessages(
  Sermon current,
  List<Sermon> library, {
  int limit = kRelatedMessagesLimit,
  bool Function(Sermon sermon)? skip,
}) {
  final currentKey = _messageKey(current);
  final seen = <String>{currentKey, current.id};
  final picked = <Sermon>[];

  // Every variant of the message on screen, the one on screen first.
  final variants = _variants(current, library);
  final series = _first(variants.map((v) => _norm(v.series)));

  final seenSeries = <String>{};
  bool usable(Sermon s) =>
      !s.isShortClip && (s.hasAudio || s.hasVideo) && !(skip?.call(s) ?? false);

  void take(Iterable<Sermon> candidates, {bool fromStart = false}) {
    for (final candidate in candidates) {
      if (picked.length >= limit) return;
      var s = candidate;
      final itsSeries = _norm(s.series);
      if (seenSeries.contains(itsSeries)) continue;
      if (fromStart && itsSeries.isNotEmpty && itsSeries != series) {
        s = seriesOf(s, library).where(usable).firstOrNull ?? s;
      }
      if (s.isShortClip || !(s.hasAudio || s.hasVideo)) continue;
      if (series.isNotEmpty && _norm(s.series) == series) continue;
      final key = _messageKey(s);
      if (seen.contains(s.id) || seen.contains(key)) continue;
      if (skip != null && skip(s)) continue;
      if (itsSeries.isNotEmpty) seenSeries.add(itsSeries);
      seen
        ..add(s.id)
        ..add(key);
      picked.add(s);
    }
  }

  final sitePicks = <String>{for (final v in variants) ...v.relatedIds};
  final when = variants.map((v) => v.publishedAt).nonNulls.firstOrNull;
  final words = _titleWords(current);
  List<Sermon> closest(Iterable<Sermon> sermons) {
    final ranked = [
      for (final (i, s) in sermons.indexed)
        (
          at: i,
          sermon: s,
          shared: _titleWords(s).intersection(words).length,
          distance: _distance(s.publishedAt, when),
        ),
    ];
    ranked.sort((a, b) {
      final byWords = b.shared.compareTo(a.shared);
      if (byWords != 0) return byWords;
      final aSite = sitePicks.contains(a.sermon.id);
      if (aSite != sitePicks.contains(b.sermon.id)) return aSite ? -1 : 1;
      final byDistance = _compareNullsLast(a.distance, b.distance);
      // List.sort is not stable: ties keep the library's order.
      return byDistance != 0 ? byDistance : a.at.compareTo(b.at);
    });
    return [for (final r in ranked) r.sermon];
  }

  // 1. The same Bible chapter.
  final chapters = {for (final v in variants) ..._chapters(v)};
  if (chapters.isNotEmpty) {
    take(closest(library.where((s) => _chapters(s).any(chapters.contains))));
    if (picked.length >= limit) return List.unmodifiable(picked);
  }

  // 2. The same theme. The catch-all says nothing about a message.
  final theme = _theme(current);
  if (theme != kOtherCategory) {
    take(closest(library.where((s) => _theme(s) == theme)), fromStart: true);
  }
  return List.unmodifiable(picked);
}

/// The part of [current]'s series preached straight after it, or null when
/// it has no series, or is its last part.
Sermon? nextInSeries(Sermon current, List<Sermon> library) {
  final parts = seriesOf(current, library);
  final key = _messageKey(current);
  final at = parts.indexWhere((s) => _messageKey(s) == key);
  return at < 0 || at + 1 >= parts.length ? null : parts[at + 1];
}

/// The parts of [current]'s series with something to play, first part
/// first, each once. Empty when it has no series.
List<Sermon> seriesOf(Sermon current, List<Sermon> library) {
  final series = _first(
    _variants(current, library).map((v) => _norm(v.series)),
  );
  if (series.isEmpty) return const [];
  final parts = [
    for (final (i, s) in library.indexed)
      if (_norm(s.series) == series && (s.hasAudio || s.hasVideo)) (i, s),
  ];
  parts.sort((a, b) {
    final byDate = _compareNullsLast(
      a.$2.publishedAt?.millisecondsSinceEpoch,
      b.$2.publishedAt?.millisecondsSinceEpoch,
    );
    if (byDate != 0) return byDate;
    // Preached the same day: the numbers in the titles decide, then the
    // library's order, newest first, read backwards.
    final byPart = _compareNullsLast(
      _partNumber(a.$2.title),
      _partNumber(b.$2.title),
    );
    return byPart != 0 ? byPart : b.$1.compareTo(a.$1);
  });
  final seen = <String>{};
  return [
    for (final (_, s) in parts)
      if (seen.add(_messageKey(s))) s.id == current.id ? current : s,
  ];
}

List<Sermon> _variants(Sermon current, List<Sermon> library) {
  final key = _messageKey(current);
  return [
    current,
    for (final s in library)
      if (s.id != current.id && _messageKey(s) == key) s,
  ];
}

/// 2 for "The Faith Walk Part 2"; null when the title has no part number.
int? _partNumber(String title) => int.tryParse(
  RegExp(r'\bpart\s*(\d+)', caseSensitive: false).firstMatch(title)?[1] ?? '',
);

String _theme(Sermon s) =>
    topicOf(title: s.title, description: s.description, category: s.category);

/// "Ephesians 6:2-4" names chapter "ephesians 6".
final RegExp _chapterOf = RegExp(r'^\s*((?:[1-3]\s*)?[a-z][a-z .]*?)\s*(\d+)');

Iterable<String> _chapters(Sermon s) sync* {
  for (final passage in s.passages) {
    final match = _chapterOf.firstMatch(passage.toLowerCase());
    if (match != null) yield '${match[1]} ${match[2]}';
  }
}

/// Words that say nothing about what a message is on.
const Set<String> _stopWords = {
  'the', 'and', 'for', 'with', 'from', 'that', 'this', 'your', 'you', 'our', //
  'are', 'how', 'what', 'who', 'why', 'when', 'part', 'into', 'his', 'her', //
  'god', 'can', 'not', 'all', 'has', 'have', 'will', 'its',
};

Set<String> _titleWords(Sermon s) => {
  for (final word in s.title.toLowerCase().split(RegExp('[^a-z]+')))
    if (word.length > 2 && !_stopWords.contains(word)) word,
};

/// The first non-empty of [values], or empty.
String _first(Iterable<String> values) =>
    values.firstWhere((v) => v.isNotEmpty, orElse: () => '');

/// One key per physical message, shared by its variants (see
/// [NoteTimelineKey.canonical]).
String _messageKey(Sermon s) => NoteTimelineKey.of(s).canonical;

String _norm(String? value) => (value ?? '').trim().toLowerCase();

/// How far apart two dates are, or null when either is unknown.
int? _distance(DateTime? a, DateTime? b) {
  if (a == null || b == null) return null;
  return a.difference(b).inMinutes.abs();
}

/// Ascending, with unknown values after every known one.
int _compareNullsLast(int? a, int? b) {
  if (a == null) return b == null ? 0 : 1;
  if (b == null) return -1;
  return a.compareTo(b);
}
