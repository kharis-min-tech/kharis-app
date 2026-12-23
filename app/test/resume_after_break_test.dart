import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/features/player/data/audio_player_service.dart';
import 'package:kharis_app/features/player/data/playback_history.dart';
import 'package:kharis_app/shared/models/sermon.dart';

import 'support/fake_cache_service.dart';
import 'support/fake_just_audio_platform.dart';

/// Picking a message up after a break goes back a few seconds, further the
/// longer the break.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const sermon = Sermon(
    id: 's1',
    title: 'Message 1',
    speaker: 'Pastor A',
    audioUrl: 'https://cdn.example/s1.mp3',
  );
  const stopped = Duration(minutes: 12);

  late FakeCacheService cache;
  late DateTime now;
  late PlaybackHistory history;

  setUp(() {
    cache = FakeCacheService();
    now = DateTime(2026, 12, 23, 9);
    history = PlaybackHistory(cache, clock: () => now);
  });

  group('how far back', () {
    for (final (away, back) in const [
      (Duration(seconds: 59), Duration.zero),
      (Duration(minutes: 1), Duration(seconds: 3)),
      (Duration(minutes: 59), Duration(seconds: 3)),
      (Duration(hours: 1), Duration(seconds: 10)),
      (Duration(hours: 23), Duration(seconds: 10)),
      (Duration(days: 1), Duration(seconds: 20)),
      (Duration(days: 90), Duration(seconds: 20)),
    ]) {
      test('after $away: $back', () {
        history.savePosition(sermon, stopped);
        now = now.add(away);
        expect(history.rewindAfterBreak(sermon), back);
        expect(history.pickUpPoint(sermon), stopped - back);
        expect(history.resumePoint(sermon), stopped, reason: 'the true place');
      });
    }

    test('never before the start', () {
      history.savePosition(sermon, const Duration(seconds: 12));
      now = now.add(const Duration(days: 2));
      expect(history.pickUpPoint(sermon), Duration.zero);
    });

    test('a place saved before this was kept resumes exactly there', () {
      cache.cachePlaybackPosition('s1', stopped.inMilliseconds);
      expect(history.pickUpPoint(sermon), stopped);
    });

    test('saving the same place again does not end the break', () {
      history.savePosition(sermon, stopped);
      now = now.add(const Duration(hours: 5));
      history.savePosition(sermon, stopped);
      expect(history.rewindAfterBreak(sermon), const Duration(seconds: 10));
    });

    test('only the latest fifty messages are remembered', () {
      for (var n = 0; n < 60; n++) {
        history.savePosition(sermon.copyWith(id: 'm$n'), stopped);
      }
      expect(cache.preferences[PlaybackHistory.heardAtKey], hasLength(50));
      now = now.add(const Duration(days: 1));
      expect(
        history.rewindAfterBreak(sermon.copyWith(id: 'm0')),
        Duration.zero,
      );
    });
  });

  group('the engine', () {
    late FakeJustAudioPlatform platform;
    late AudioPlayerService service;

    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 5));

    setUp(() {
      platform = FakeJustAudioPlatform.install();
      service = AudioPlayerService(cache, history: history);
    });
    tearDown(() => service.dispose());

    void expectNear(Duration? actual, Duration expected) => expect(
      (actual! - expected).abs(),
      lessThan(const Duration(milliseconds: 900)),
      reason: '$actual, expected about $expected',
    );

    /// Plays from [stopped], then pauses there.
    Future<void> pauseThere() async {
      await service.play(sermon, startAt: stopped);
      await settle();
      await service.pause();
      await settle();
    }

    test('Play after a long pause goes back, once', () async {
      await pauseThere();
      now = now.add(const Duration(hours: 2));

      await service.resume();
      await settle();
      expectNear(service.position, stopped - const Duration(seconds: 10));

      await service.pause();
      await settle();
      await service.resume();
      await settle();
      expectNear(service.position, stopped - const Duration(seconds: 10));
      expect(platform.player!.loads, hasLength(1), reason: 'no reload');
    });

    test('Play after a short pause carries straight on', () async {
      await pauseThere();
      now = now.add(const Duration(seconds: 20));
      await service.resume();
      await settle();
      expectNear(service.position, stopped);
    });

    test('a place chosen on the seek bar while paused is kept', () async {
      await pauseThere();
      now = now.add(const Duration(hours: 2));
      await service.seek(const Duration(minutes: 20));
      await service.resume();
      await settle();
      expectNear(service.position, const Duration(minutes: 20));
    });

    test('opened again days later, it starts a little earlier', () async {
      history.savePosition(sermon, stopped);
      now = now.add(const Duration(days: 3));
      await service.play(sermon);
      await settle();
      expectNear(
        platform.player!.loads.single.initialPosition,
        stopped - const Duration(seconds: 20),
      );
    });

    test(
      'a long phone call goes back too, once it hands playback back',
      () async {
        await settle();
        await service.dispose();
        final calls = StreamController<AudioInterruptionEvent>.broadcast();
        addTearDown(calls.close);
        platform = FakeJustAudioPlatform.install();
        service = AudioPlayerService(
          cache,
          history: history,
          interruptions: calls.stream,
          becomingNoisy: const Stream.empty(),
        );
        await service.play(sermon, startAt: stopped);
        await settle();

        calls.add(AudioInterruptionEvent(true, AudioInterruptionType.pause));
        await settle();
        now = now.add(const Duration(minutes: 5));
        calls.add(AudioInterruptionEvent(false, AudioInterruptionType.pause));
        await settle();

        expect(platform.player!.playing, isTrue);
        expectNear(service.position, stopped - const Duration(seconds: 3));
      },
    );

    test('back at launch it shows the true place, and goes back only when '
        'played', () async {
      history.savePosition(sermon, stopped);
      now = now.add(const Duration(days: 3));
      await service.loadPaused(sermon);
      await settle();
      expectNear(service.position, stopped);

      await service.resume();
      await settle();
      expectNear(service.position, stopped - const Duration(seconds: 20));
    });
  });
}
