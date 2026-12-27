import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/features/player/data/playback_history.dart';
import 'package:kharis_app/shared/models/sermon.dart';

import 'support/fake_cache_service.dart';

/// When each message was last played, for the queue's "Earlier today".
void main() {
  Sermon sermon(int n) => Sermon(
    id: 's$n',
    title: 'Message $n',
    speaker: 'Pastor A',
    audioUrl: 'https://cdn.example/s$n.mp3',
  );

  late FakeCacheService cache;
  late DateTime now;
  late PlaybackHistory history;
  final morning = DateTime(2026, 12, 19);

  setUp(() {
    cache = FakeCacheService();
    now = DateTime(2026, 12, 18, 21);
    history = PlaybackHistory(cache, clock: () => now);
  });

  List<String> ids(List<Sermon> list) => [for (final s in list) s.id];

  test('only messages played since the time asked, newest first', () {
    history.recordPlay(sermon(1)); // yesterday evening
    now = DateTime(2026, 12, 19, 7);
    history.recordPlay(sermon(2));
    now = DateTime(2026, 12, 19, 8);
    history.recordPlay(sermon(3));

    expect(ids(history.playedSince(morning)), ['s3', 's2']);
  });

  test('playing a message again moves it to now', () {
    now = DateTime(2026, 12, 19, 7);
    history.recordPlay(sermon(1));
    history.recordPlay(sermon(2));
    now = DateTime(2026, 12, 19, 9);
    history.recordPlay(sermon(1));

    expect(ids(history.playedSince(morning)), ['s1', 's2']);
  });

  test('at most max', () {
    now = DateTime(2026, 12, 19, 7);
    for (var n = 1; n <= 25; n++) {
      history.recordPlay(sermon(n));
    }

    expect(history.playedSince(morning), hasLength(20));
    expect(history.playedSince(morning, max: 3), hasLength(3));
  });

  test('the time survives a catalogue refresh of the snapshots', () {
    now = DateTime(2026, 12, 19, 7);
    history.recordPlay(sermon(1));

    history.refreshSnapshots([
      Sermon(
        id: 's1',
        title: 'Message 1 (new artwork)',
        speaker: 'Pastor A',
        audioUrl: 'https://cdn.example/s1.mp3',
      ),
    ]);

    expect(ids(history.playedSince(morning)), ['s1']);
  });

  test('the live stream is never stamped', () {
    now = DateTime(2026, 12, 19, 7);
    history.recordPlay(
      const Sermon(
        id: PlaybackHistory.liveSermonId,
        title: 'Live',
        speaker: '',
        audioUrl: 'https://cdn.example/live.m3u8',
      ),
    );

    expect(history.playedSince(morning), isEmpty);
  });
}
