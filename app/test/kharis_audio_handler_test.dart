import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';

import 'package:kharis_app/features/player/data/audio_player_service.dart';
import 'package:kharis_app/features/player/data/kharis_audio_handler.dart';
import 'package:kharis_app/shared/models/sermon.dart';

import 'support/fake_cache_service.dart';
import 'support/fake_just_audio_platform.dart';

/// The OS media controls (notification, lock screen) over the REAL
/// [AudioPlayerService] and a fake just_audio platform: every control drives
/// the same service path as the in-app buttons, and the OS sees the message
/// and state the app is in.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Sermon sermon(int n, {Duration? duration}) => Sermon(
    id: 's$n',
    title: 'Message $n',
    speaker: 'Pastor $n',
    audioUrl: 'https://cdn.example/s$n.mp3',
    artworkUrl: 'https://cdn.example/s$n.jpg',
    series: 'Series $n',
    duration: duration,
  );
  final library = [for (var n = 1; n <= 4; n++) sermon(n)];
  const end = FakeAudioPlatformPlayer.itemDuration;
  final brand = Uri.file('/app-support/now_playing_artwork.png');

  late FakeJustAudioPlatform platform;
  late AudioPlayerService service;
  late KharisAudioHandler handler;
  late int relinks;

  FakeAudioPlatformPlayer native() => platform.player!;
  PlaybackState state() => handler.playbackState.value;
  List<MediaAction> controls() => [for (final c in state().controls) c.action];

  /// Lets just_audio and the handler relay platform events.
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 5));

  /// just_audio extrapolates a playing position from the last event.
  void expectNear(Duration actual, Duration expected) =>
      expect(actual.inMilliseconds, closeTo(expected.inMilliseconds, 1000));

  setUp(() {
    platform = FakeJustAudioPlatform.install();
    service = AudioPlayerService(FakeCacheService());
    relinks = 0;
    handler = KharisAudioHandler(
      brandArtwork: brand,
      restoreButtons: () async => relinks++,
    )..attach(service);
  });

  tearDown(() async {
    handler.detach(service);
    await service.dispose();
  });

  test(
    'shows the message: title, speaker, series, artwork and length',
    () async {
      await service.play(library[1], queue: library);
      await settle();

      final item = handler.mediaItem.value!;
      expect(item.id, 's2');
      expect(item.title, 'Message 2');
      expect(item.artist, 'Pastor 2');
      expect(item.album, 'Series 2');
      expect(item.artUri, Uri.parse('https://cdn.example/s2.jpg'));
      expect(item.duration, end, reason: 'learned from the engine');
      expect(handler.queue.value.map((i) => i.id), ['s1', 's2', 's3', 's4']);
      expect(state().queueIndex, 1);
    },
  );

  test('a message without artwork shows the brand artwork file; one with '
      'artwork shows its URL', () async {
    final bare = Sermon(
      id: 'bare',
      title: 'In Spirit And Truth',
      speaker: 'Pastor A',
      audioUrl: 'https://cdn.example/bare.mp3',
    );
    await service.play(bare, queue: [bare, library[0]]);
    await settle();

    expect(handler.mediaItem.value?.artUri, brand);
    expect(handler.mediaItem.value!.artUri!.scheme, 'file');

    await service.skipToNext();
    await settle();

    expect(handler.mediaItem.value?.id, 's1');
    expect(
      handler.mediaItem.value?.artUri,
      Uri.parse('https://cdn.example/s1.jpg'),
    );
    expect(handler.queue.value.map((i) => i.artUri), [
      brand,
      Uri.parse('https://cdn.example/s1.jpg'),
    ]);
  });

  test('Android: -15, play/pause and +15 keep their places whatever the '
      "message's place in its list", () async {
    List<String> labels() => [for (final c in state().controls) c.label];
    const fixed = [
      'Back 15 seconds',
      'Pause',
      'Forward 15 seconds',
      'Previous message',
    ];

    // The first, a middle and the last message, and one on its own.
    for (final (sermon, queue, next) in [
      (library.first, library, true),
      (library[1], library, true),
      (library.last, library, false),
      (library.first, null, false),
    ]) {
      await service.play(sermon, queue: queue);
      await settle();
      expect(labels(), [...fixed, if (next) 'Next message']);
      expect(state().androidCompactActionIndices, [0, 1, 2]);
      // The system's own Previous / Next would take the places beside Play.
      expect(controls(), isNot(contains(MediaAction.skipToPrevious)));
      expect(controls(), isNot(contains(MediaAction.skipToNext)));
    }
  });

  test('the phone\'s buttons are reconnected each time a message loads or '
      'starts playing, and not in between', () async {
    await service.play(library[0], queue: library);
    await settle();
    expect(relinks, greaterThan(0));

    final before = relinks;
    await service.seek(const Duration(minutes: 1));
    await service.pause();
    await settle();
    expect(relinks, before);

    // Closed and opened again: the service behind the card may be a new one.
    await service.resume();
    await settle();
    expect(relinks, before + 1);
  });

  test('Android: the Previous and Next buttons walk the queue', () async {
    await service.play(library[1], queue: library);
    await settle();

    await handler.customAction(
      KharisAudioHandler.nextMessage.customAction!.name,
    );
    await settle();
    expect(service.currentSermon?.id, library[2].id);

    await handler.customAction(
      KharisAudioHandler.previousMessage.customAction!.name,
    );
    await settle();
    expect(service.currentSermon?.id, library[1].id);
  });

  test('iOS controls: back 15, play/pause, forward 15 (the compact three), '
      'Previous / Next only with neighbours, and scrubbing', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await service.play(library[1], queue: library);
    await settle();

    expect(controls(), [
      MediaAction.skipToPrevious,
      MediaAction.rewind,
      MediaAction.pause,
      MediaAction.fastForward,
      MediaAction.skipToNext,
    ]);
    expect(state().androidCompactActionIndices, [1, 2, 3]);
    expect(
      state().systemActions,
      containsAll([
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
      ]),
    );
    expect(state().playing, isTrue);
    expect(state().processingState, AudioProcessingState.ready);

    await service.play(library[0]);
    await settle();
    expect(controls(), [
      MediaAction.rewind,
      MediaAction.pause,
      MediaAction.fastForward,
    ], reason: 'a message on its own has no Previous / Next');
    expect(state().androidCompactActionIndices, [0, 1, 2]);
  });

  group('every control drives the service', () {
    setUp(() async {
      await service.play(library[1], queue: library);
      await settle();
    });

    test('rewind goes back 15 s, never before the start', () async {
      await service.seek(const Duration(minutes: 5));
      await handler.rewind();
      expectNear(native().position, const Duration(minutes: 4, seconds: 45));

      await service.seek(const Duration(seconds: 10));
      await handler.rewind();
      expect(native().position, Duration.zero);
    });

    test('fast-forward goes on 15 s, never past the end', () async {
      await service.seek(const Duration(minutes: 5));
      await handler.fastForward();
      expectNear(native().position, const Duration(minutes: 5, seconds: 15));

      await service.seek(end - const Duration(seconds: 10));
      await handler.fastForward();
      expect(native().position, end);
    });

    test('pause and play', () async {
      await handler.pause();
      await settle();
      expect(native().playing, isFalse);
      expect(state().playing, isFalse);
      expect(controls(), contains(MediaAction.play));

      await handler.play();
      await settle();
      expect(native().playing, isTrue);
      expect(state().playing, isTrue);
      expect(controls(), contains(MediaAction.pause));
    });

    test('seek (scrubbing)', () async {
      await handler.seek(const Duration(minutes: 12));
      expect(native().position, const Duration(minutes: 12));
    });

    test('Next and Previous walk the queue and update the message', () async {
      await handler.skipToNext();
      await settle();
      expect(service.currentSermon?.id, 's3');
      expect(handler.mediaItem.value?.id, 's3');
      expect(state().queueIndex, 2);

      await handler.skipToPrevious();
      await settle();
      expect(service.currentSermon?.id, 's2');
      expect(handler.mediaItem.value?.id, 's2');
    });

    test('swiping the app away stops the message and clears the '
        'notification', () async {
      await handler.onTaskRemoved();
      expect(service.currentSermon, isNull);
      expect(handler.playbackState.value.playing, isFalse);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.idle,
      );
    });

    test('a stop from the phone while playing only pauses: the message, its '
        'place and its queue are still there to carry on', () async {
      await service.seek(const Duration(minutes: 14));
      await handler.stop();
      await settle();
      expect(native().playing, isFalse);
      expect(service.currentSermon?.id, 's2');
      expect(handler.mediaItem.value?.id, 's2');
      expect(state().processingState, AudioProcessingState.ready);

      await handler.play();
      await settle();
      expect(native().playing, isTrue);
      expectNear(native().position, const Duration(minutes: 14));
    });

    test("another app's card swiped away (Samsung: stop, then the "
        'notification removed) leaves the message playing', () async {
      await service.seek(const Duration(minutes: 14));
      await handler.stop();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await handler.onNotificationDeleted();
      await settle();
      expect(native().playing, isTrue);
      expect(state().playing, isTrue);
      expect(service.currentSermon?.id, 's2');
      expectNear(native().position, const Duration(minutes: 14));

      // That stop is used up: paused by hand and swiped away, it closes.
      await handler.pause();
      await settle();
      await handler.onNotificationDeleted();
      await settle();
      expect(service.currentSermon, isNull);
    });

    test('the notification swiped away while playing comes back, and the '
        'message plays on', () async {
      final posted = <String?>[];
      final sub = handler.mediaItem.skip(1).listen((m) => posted.add(m?.id));
      addTearDown(sub.cancel);
      await handler.onNotificationDeleted();
      await settle();
      expect(native().playing, isTrue);
      expect(posted, ['s2']);
    });

    test(
      'the notification swiped away once paused closes the message',
      () async {
        await handler.pause();
        await settle();
        await handler.onNotificationDeleted();
        await settle();
        expect(service.currentSermon, isNull);
        expect(state().processingState, AudioProcessingState.idle);
      },
    );

    test('stop once paused clears the notification', () async {
      await handler.pause();
      await settle();
      await handler.stop();
      await settle();

      expect(service.currentSermon, isNull);
      expect(handler.mediaItem.value, isNull);
      expect(handler.queue.value, isEmpty);
      expect(state().processingState, AudioProcessingState.idle);
      expect(state().playing, isFalse);
    });
  });

  test('a failed retry shows the message paused, with Play', () async {
    final defaultBackoff = AudioPlayerService.recoveryBackoff;
    AudioPlayerService.recoveryBackoff = const [Duration.zero];
    addTearDown(() => AudioPlayerService.recoveryBackoff = defaultBackoff);
    await service.play(library[1], queue: library);
    await settle();
    await native().seek(SeekRequest(position: const Duration(minutes: 3)));
    await settle();

    final reported = service.failureStream
        .firstWhere((failure) => failure != null)
        .timeout(const Duration(seconds: 2));
    platform.failNextLoad = true;
    native().failStream(idle: true);
    await reported;
    await settle();

    expect(handler.mediaItem.value?.id, 's2');
    expect(state().playing, isFalse);
    expect(
      state().processingState,
      AudioProcessingState.ready,
      reason: 'idle would take the notification down',
    );
    expect(controls(), contains(MediaAction.play));
  });

  test('a dropped stream that reloads silently never reads as paused to the '
      'OS (Android would demote the foreground service, then refuse to '
      'promote it again from the lock screen)', () async {
    await service.play(library[1], queue: library);
    await settle();
    await native().seek(SeekRequest(position: const Duration(minutes: 3)));
    await settle();
    expect(state().playing, isTrue);

    final seen = <bool>[];
    final sub = handler.playbackState.listen((s) => seen.add(s.playing));
    // Android's fatal error: ExoPlayer idles; the service reloads silently.
    native().failStream(idle: true);
    await settle();
    await settle();
    await sub.cancel();

    expect(service.failure, isNull, reason: 'the reload succeeded');
    expect(native().playing, isTrue);
    expect(state().processingState, AudioProcessingState.ready);
    expect(
      seen,
      everyElement(isTrue),
      reason:
          'audio_service stops the foreground service and drops its wake '
          'lock on every playing -> paused edge; promoting it again from the '
          'background throws ForegroundServiceStartNotAllowedException on '
          'Android 12+',
    );
  });

  test('a call or a message chime holds the message: the OS sees it '
      'buffering, never paused, and playing again afterwards', () async {
    final interruptions = StreamController<AudioInterruptionEvent>.broadcast();
    addTearDown(interruptions.close);
    handler.detach(service);
    await service.dispose();
    service = AudioPlayerService(
      FakeCacheService(),
      interruptions: interruptions.stream,
      becomingNoisy: const Stream<void>.empty(),
    );
    handler.attach(service);
    await settle();
    await service.play(library[1], queue: library);
    await settle();
    expect(state().playing, isTrue);

    final seen = <bool>[];
    final sub = handler.playbackState.listen((s) => seen.add(s.playing));
    interruptions.add(
      AudioInterruptionEvent(true, AudioInterruptionType.pause),
    );
    await settle();

    expect(native().playing, isFalse, reason: 'the sound really stops');
    expect(state().playing, isTrue);
    expect(state().processingState, AudioProcessingState.buffering);

    interruptions.add(
      AudioInterruptionEvent(false, AudioInterruptionType.pause),
    );
    await settle();
    await sub.cancel();

    expect(native().playing, isTrue);
    expect(state().playing, isTrue);
    expect(
      seen,
      everyElement(isTrue),
      reason:
          'audio_service stops the foreground service on every playing -> '
          'paused edge and Android 12+ refuses to start it again from the '
          'background; the app then played on unprotected until Android '
          'froze it (tester report)',
    );
  });

  test('between reload attempts the OS still sees the message playing '
      '(buffering), not paused', () async {
    final defaultBackoff = AudioPlayerService.recoveryBackoff;
    AudioPlayerService.recoveryBackoff = const [
      Duration.zero,
      Duration(milliseconds: 40),
    ];
    addTearDown(() => AudioPlayerService.recoveryBackoff = defaultBackoff);
    await service.play(library[1], queue: library);
    await settle();

    final seen = <bool>[];
    final sub = handler.playbackState.listen((s) => seen.add(s.playing));
    platform.failNextLoad = true;
    native().failStream(idle: true);
    await settle();
    await settle();

    expect(service.recovering, isTrue, reason: 'first reload failed');
    expect(state().playing, isTrue);
    expect(state().processingState, AudioProcessingState.buffering);

    await Future<void>.delayed(const Duration(milliseconds: 100));
    await sub.cancel();
    expect(service.recovering, isFalse);
    expect(state().playing, isTrue);
    expect(
      seen,
      everyElement(isTrue),
      reason:
          'audio_service stops the foreground service and drops its wake '
          'lock on every playing -> paused edge; promoting it again from the '
          'background throws ForegroundServiceStartNotAllowedException on '
          'Android 12+',
    );
  });

  test(
    'follows a hand-off from video: the new message, at its point',
    () async {
      await service.play(library[0]);
      await settle();
      // Audio -> video released the engine; video -> audio starts the twin.
      await service.stop();
      await settle();
      expect(handler.mediaItem.value, isNull);

      await service.play(
        library[2],
        startAt: const Duration(minutes: 8),
        queue: library,
      );
      await settle();

      expect(handler.mediaItem.value?.id, 's3');
      expect(state().playing, isTrue);
      expectNear(state().updatePosition, const Duration(minutes: 8));
    },
  );

  test('detaching the service clears the OS controls', () async {
    await service.play(library[0]);
    await settle();

    handler.detach(service);

    expect(handler.mediaItem.value, isNull);
    expect(state().processingState, AudioProcessingState.idle);
    handler.attach(service);
  });
}
