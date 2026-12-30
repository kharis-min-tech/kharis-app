import '../../../shared/models/sermon.dart';
import 'daily_content_repository.dart';

/// Manual choices win. The import worker can send the same calendar to
/// everyone. Older feeds and offline archives use a deterministic rotation.
DailyMessage? selectDailyMessage({
  required DateTime day,
  required DailyMessage? manual,
  required List<Sermon> newestFirst,
  Map<String, String> calendar = const {},
}) {
  if (manual != null) return manual;
  if (newestFirst.isEmpty) return null;
  final latest = newestFirst.first.id;
  final ids = <String>{};
  for (final s in newestFirst) {
    if (s.id == latest ||
        s.id.trim().isEmpty ||
        s.title.trim().isEmpty ||
        s.isShortClip ||
        (s.duration != null && s.duration! < kMinMessageLength)) {
      continue;
    }
    final uri = Uri.tryParse(s.audioUrl.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        !['http', 'https'].contains(uri.scheme)) {
      continue;
    }
    ids.add(s.id);
  }
  if (ids.isEmpty) return null;
  final central = calendar[readingDateKey(day)];
  if (central != null && ids.contains(central)) {
    return DailyMessage(sermonId: central);
  }
  final ordered = ids.toList()..sort();
  // Calendar days, independent of DST. Walk the complete pool without
  // replacement, using a coprime stride to mix adjacent series.
  final index = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(2026)).inDays;
  final stride = ordered.length % 97 == 0 ? 1 : 97;
  return DailyMessage(sermonId: ordered[(index * stride) % ordered.length]);
}
