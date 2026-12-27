import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';

import 'package:kharis_app/features/player/data/audio_player_service.dart';
import 'package:kharis_app/features/player/data/playback_history.dart';
import 'package:kharis_app/features/player/data/sleep_timer.dart';
import 'package:kharis_app/shared/models/sermon.dart';

import 'support/fake_cache_service.dart';
import 'support/fake_just_audio_platform.dart';

/// The sleep timer on the REAL engine: a sleeping listener keeps their place,
/// nothing is marked finished that was not heard, and nothing plays on all
/// night.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Sermon sermon(int n) => Sermon(
    id: 's$n',
    title: 'Message $n',
    speaker: 'Pastor A',
    audioUrl: 'https://cdn.example/s$n.mp3',
  );
  final library = [for (var n = 1; n <= 3; n++) sermon(n)];

  late FakeJustAudioPlatform platform;
  late FakeCacheService cache;
  late AudioPlayerService audio;
  late SleepTimer timer;

  FakeAudioPlatformPlayer native() => platform.player!;
  Future<void> settle([int ms = 5]) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  Future<void> until(bool Function() done) async {
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (!done()) {
      if (DateTime.now().isAfter(deadline)) fail('condition never met');
      await settle();
    }
  }

  setUp(() async {
    platform = FakeJustAudioPlatform.install();
    cache = FakeCacheService();
    audio = AudioPlayerService(cache);
    timer = SleepTimer(
      audio,
      tick: const Duration(milliseconds: 10),
      fade: const Duration(milliseconds: 100),
    );
    await audio.play(library[1], queue: library);
    await settle();
  });

  tearDown(() async {
    await timer.dispose();
    await audio.dispose();
  });

  group('a countdown', () {
    test('counts listening time only: a pause stops the clock', () async {
      await timer.start(const Duration(seconds: 5));
      await audio.pause();
      await settle();
      final paused = timer.state.value.remaining;

      await settle(80);

      expect(timer.state.value.remaining, paused);
      expect(timer.state.value.isOn, isTrue);
    });

    test('fades out, goes back to where the fade began and pauses there; '
        'nothing is marked finished', () async {
      await native().seek(SeekRequest(position: const Duration(minutes: 5)));
      await settle();
      await timer.start(const Duration(milliseconds: 300));

      // The fade has begun; the member drifts on, asleep.
      await until(() => native().volume < 1);
      final fadeFrom = audio.position;
      await native().seek(
        SeekRequest(position: fadeFrom + const Duration(seconds: 40)),
      );
      await until(() => !timer.state.value.isOn);
      await settle();

      final faded = native().volumes.where((v) => v < 1).toList();
      expect(faded.length, greaterThan(2), reason: 'a fade, not a cut');
      expect(faded, orderedEquals([...faded]..sort((a, b) => b.compareTo(a))));
      expect(native().playing, isFalse);
      expect(native().volume, 1.0, reason: 'volume back for next time');
      final history = PlaybackHistory(cache);
      expect(
        history.savedPosition(library[1]).inSeconds,
        closeTo(fadeFrom.inSeconds, 1),
      );
      expect(history.progressOf(library[1]), isNot(isA<Finished>()));
    });

    test('turning it off mid-fade puts the volume back', () async {
      await timer.start(const Duration(milliseconds: 150));
      await until(() => native().volume < 1);

      await timer.cancel();
      await settle();

      expect(native().volume, 1.0);
      expect(native().playing, isTrue);
      expect(timer.state.value.isOn, isFalse);
    });
  });

  group('end of this message', () {
    test('the next message is not lined up, whatever Autoplay says', () async {
      expect(audio.autoplay, isTrue);
      await timer.endOfMessage();
      await settle();

      expect(audio.nativeWindow, ['s1', 's2']);
    });

    test(
      'at the end it pauses there: finished, and nothing else plays',
      () async {
        await timer.endOfMessage();
        await settle();

        native().complete();
        await until(() => !timer.state.value.isOn);
        await settle();

        expect(native().playing, isFalse);
        expect(audio.currentSermon?.id, 's2');
        expect(PlaybackHistory(cache).progressOf(library[1]), isA<Finished>());
      },
    );

    test('playing again lets Autoplay line the next message up', () async {
      await timer.endOfMessage();
      await settle();
      native().complete();
      await until(() => !timer.state.value.isOn);

      await audio.resume();
      await until(() => audio.nativeWindow.length == 3);

      expect(audio.nativeWindow, ['s1', 's2', 's3']);
    });

    test('choosing a countdown instead lets the hold go', () async {
      await timer.endOfMessage();
      await settle();

      await timer.start(const Duration(minutes: 15));
      await settle();

      expect(audio.nativeWindow, ['s1', 's2', 's3']);
    });

    test('a countdown set after the held message ended lets the hold go '
        'too', () async {
      await timer.endOfMessage();
      await settle();
      native().complete();
      await until(() => !timer.state.value.isOn);

      await timer.start(const Duration(minutes: 15));
      await audio.resume();
      await until(() => audio.nativeWindow.length == 3);
    });
  });
}
