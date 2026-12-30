import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;

import 'package:kharis_app/features/player/data/audio_player_service.dart';
import 'package:kharis_app/features/player/data/kharis_audio_handler.dart';
import 'package:kharis_app/shared/models/sermon.dart';

import 'support/fake_cache_service.dart';
import 'support/fake_just_audio_platform.dart';

/// Hundreds of random taps on the REAL engine and the REAL notification
/// handler: whatever the order, the app, its queue, the phone's notification
/// and the native player must name the same message, and opening the app
/// again must bring the same queue back.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Sermon sermon(int n) => Sermon(
    id: 's$n',
    title: 'Message $n',
    speaker: 'Pastor A',
    audioUrl: 'https://cdn.example/s$n.mp3',
    duration: const Duration(minutes: 30),
  );
  final library = [for (var n = 1; n <= 12; n++) sermon(n)];

  late FakeJustAudioPlatform platform;
  late FakeCacheService cache;
  late KharisAudioHandler handler;
  late AudioPlayerService service;

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 4));
  List<String> ids(Iterable<Sermon> list) => [for (final s in list) s.id];

  void open() {
    handler = KharisAudioHandler();
    service = AudioPlayerService(
      cache,
      pickNext: (queue, declined) {
        final held = {...ids(queue.items), ...declined};
        return library.where((s) => !held.contains(s.id)).firstOrNull;
      },
    );
    handler.attach(service);
  }

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    platform = FakeJustAudioPlatform.install();
    cache = FakeCacheService();
    open();
  });
  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    await service.dispose();
  });

  void expectInStep(String after) {
    final queue = service.queue;
    if (queue == null) {
      expect(service.currentSermon, isNull, reason: after);
      expect(handler.mediaItem.value, isNull, reason: after);
      return;
    }
    expect(ids(queue.items).toSet().length, queue.items.length, reason: after);
    expect(service.currentSermon?.id, queue.current.id, reason: after);
    expect(handler.mediaItem.value?.id, queue.current.id, reason: after);
    final state = handler.playbackState.value;
    expect(state.queueIndex, queue.index, reason: after);
    expect(
      handler.queue.value.map((i) => i.id),
      ids(queue.items),
      reason: after,
    );
    expect(
      state.controls.contains(KharisAudioHandler.nextMessage),
      queue.hasNext,
      reason: after,
    );
    if (service.processingState != ProcessingState.idle) {
      expect(
        service.nativeWindow[platform.player!.index!],
        queue.current.id,
        reason: '$after: the native player is on another message',
      );
      if (queue.hasNext) {
        expect(service.nativeWindow, contains(queue.next!.id), reason: after);
      }
    }
  }

  /// Checks once everything asked for has landed: work still in flight gets
  /// a moment, a lasting mismatch fails.
  Future<void> expectSettled(String after) async {
    for (var tries = 0; tries < 40; tries++) {
      try {
        expectInStep(after);
        return;
      } catch (_) {
        await settle();
      }
    }
    expectInStep(after);
  }

  for (var seed = 0; seed < 25; seed++) {
    test('random taps stay in step (seed $seed)', () async {
      final random = Random(seed);
      Sermon any() => library[random.nextInt(library.length)];
      final log = <String>[];
      await service.play(library[2], queue: library.sublist(0, 6));
      await settle();
      expectInStep('start');

      final actions = <String, Future<void> Function()>{
        'next': () => service.skipToNext(),
        'notification next': () => handler.customAction('kharis.next'),
        'notification previous': () => handler.customAction('kharis.previous'),
        'play a list': () => service.play(any(), queue: library),
        'play one': () => service.play(any()),
        'play next': () => service.playNext(any()),
        'add': () => service.addToQueue(any()),
        'pause': () => handler.pause(),
        'resume': () => handler.play(),
        'back': () => handler.rewind(),
        'forward': () => handler.fastForward(),
        'autoplay': () => service.setAutoplay(random.nextBool()),
        'clear yours': () => service.clearYours(),
        'clear rest': () => service.clearRest(),
        'remove': () async {
          final n = service.queue?.items.length ?? 0;
          if (n > 0) await service.removeFromQueue(random.nextInt(n));
        },
        'move': () async {
          final n = service.queue?.items.length ?? 0;
          if (n > 1) {
            await service.moveInQueue(random.nextInt(n), random.nextInt(n));
          }
        },
        'tap a row': () async {
          final n = service.queue?.items.length ?? 0;
          if (n > 0) await service.skipToQueueItem(random.nextInt(n));
        },
      };
      for (var step = 0; step < 40; step++) {
        final name = actions.keys.elementAt(random.nextInt(actions.length));
        log.add(name);
        // Half the taps land before the one before them has finished.
        final done = actions[name]!();
        if (random.nextBool()) {
          await done;
          await settle();
          await expectSettled('seed $seed, step $step: ${log.join(', ')}');
        } else {
          unawaited(done);
        }
      }
      await settle();
      await settle();
      await expectSettled('seed $seed, end: ${log.join(', ')}');

      // The app closes and opens again.
      final before = service.queue!;
      await service.dispose();
      open();
      await service.loadPaused(before.current);
      await expectSettled('reopened');
      expect(service.queue, before, reason: 'reopened: ${log.join(', ')}');
      expectInStep('reopened: ${log.join(', ')}');
    });
  }

  test('two quick taps on Next move two messages', () async {
    await service.play(library[0], queue: library);
    await settle();
    unawaited(service.skipToNext());
    unawaited(service.skipToNext());
    await settle();
    await settle();
    expect(service.currentSermon?.id, 's3');
    expectInStep('two taps');
  });

  test('closed from the notification, then Play from a headset', () async {
    await service.play(library[0], queue: library.sublist(0, 4));
    await service.addToQueue(library[8]);
    await settle();
    final before = service.queue!;
    await handler.pause();
    await handler.stop();
    await settle();
    expect(service.queue, isNull);
    await service.loadPaused(before.current);
    await settle();
    expect(service.queue, before);
    expectInStep('back');
  });

  test('a skip tapped while the next choice loads lands on that message, '
      'where it was asked to', () async {
    await service.play(library[2], queue: library);
    await settle();
    unawaited(service.play(library[7], queue: library));
    unawaited(service.seekBy(const Duration(seconds: 15)));
    await expectSettled('skip during a load');
    expect(service.currentSermon?.id, 's8');
    expect(service.position.inSeconds, 15);
  });
}
