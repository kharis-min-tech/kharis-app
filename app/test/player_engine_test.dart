import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';

import 'package:kharis_app/features/player/data/audio_player_service.dart';
import 'package:kharis_app/features/player/data/playback_history.dart';
import 'package:kharis_app/shared/models/sermon.dart';

import 'support/fake_cache_service.dart';
import 'support/fake_just_audio_platform.dart';

/// The REAL [AudioPlayerService] over a fake just_audio platform: proves the
/// engine contract (non-blocking play, queue window, Previous / Next, resume
/// points, persisted speed) rather than a stand-in's behaviour.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Sermon sermon(int n, {String? videoId}) => Sermon(
    id: 's$n',
    title: 'Message $n',
    speaker: 'Pastor A',
    audioUrl: 'https://cdn.example/s$n.mp3',
    videoId: videoId,
  );
  final library = [for (var n = 1; n <= 5; n++) sermon(n)];

  late FakeJustAudioPlatform platform;
  late FakeCacheService cache;
  late AudioPlayerService service;

  FakeAudioPlatformPlayer native() => platform.player!;

  /// Lets just_audio relay platform events to its streams.
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 5));

  /// Waits until [done] holds, checking every few milliseconds. A fixed
  /// [settle] can run out while the whole suite loads the machine; this
  /// only fails when the condition truly never comes.
  Future<void> until(
    bool Function() done, {
    Duration limit = const Duration(seconds: 10),
  }) async {
    final deadline = DateTime.now().add(limit);
    while (!done()) {
      if (DateTime.now().isAfter(deadline)) {
        fail('condition not met within $limit');
      }
      await settle();
    }
  }

  setUp(() {
    platform = FakeJustAudioPlatform.install();
    cache = FakeCacheService();
    service = AudioPlayerService(cache);
  });

  tearDown(() => service.dispose());

  test(
    'play() returns once the engine runs, without waiting for a pause',
    () async {
      // Before the fix this future only completed when playback paused, so
      // every caller sequencing work after it (handoff seek, note anchor,
      // history) hung until the member pressed pause.
      final started = await service
          .play(library[0])
          .timeout(const Duration(seconds: 2));

      expect(started, isTrue);
      await settle();
      expect(native().playing, isTrue, reason: 'still playing after return');
    },
  );

  test('stop() survives the background plugin failing to dispose (Android '
      'audio-to-video switch) and still clears playback state', () async {
    await service.play(library[0]);
    await settle();
    platform.failDispose = true;

    // Before the guard, just_audio's UnimplementedError escaped stop() and
    // left currentSermon set on an engine that had already stopped.
    await expectLater(service.stop(), completes);
    expect(service.currentSermon, isNull);
    platform.failDispose = false;
  });

  group('a message asked for while the last one is still being put back '
      '(the app opened from closed by a shared link)', () {
    for (final (name, wanted) in [('the same', 0), ('another', 1)]) {
      for (final (moment, ms) in [
        ('before the engine is up', 0),
        ('while it is coming up', 20),
      ]) {
        test('$name message, $moment, plays', () async {
          platform.holdInit = Future<void>.delayed(
            const Duration(milliseconds: 60),
          );
          unawaited(service.loadPaused(library[0]));
          await Future<void>.delayed(Duration(milliseconds: ms));

          final started = await service
              .play(library[wanted], startAt: const Duration(seconds: 195))
              .timeout(const Duration(seconds: 5), onTimeout: () => false);

          expect(started, isTrue);
          await until(() => native().playing);
          expect(service.currentSermon?.id, library[wanted].id);
          expect(service.failure, isNull);
          expect(native().position, const Duration(seconds: 195));
        });
      }
    }
  });

  test('three quick taps just after opening play the last one', () async {
    platform.holdInit = Future<void>.delayed(const Duration(milliseconds: 60));
    unawaited(service.loadPaused(library[0]));
    final taps = <Future<bool>>[];
    for (final n in [1, 2, 3]) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      taps.add(service.play(library[n]));
    }
    final started = await Future.wait(taps).timeout(const Duration(seconds: 5));
    expect(started, [false, false, true]);
    await until(() => native().playing);
    expect(service.currentSermon?.id, 's4');
    expect(service.failure, isNull);
  });

  group('a stream that drops mid-playback', () {
    final defaultBackoff = AudioPlayerService.recoveryBackoff;

    Future<void> playAt(Duration at) async {
      await service.play(library[1], queue: library);
      await settle();
      await native().seek(SeekRequest(position: at));
      await settle();
    }

    Future<bool> playingFlag() async =>
        (await service.playerStateStream.first).playing;

    /// just_audio extrapolates a playing position from the last event, so
    /// the point handed on is the seek target plus a few milliseconds.
    void expectNear(Duration? actual, Duration expected) =>
        expect(actual?.inMilliseconds, closeTo(expected.inMilliseconds, 1000));

    test('is reloaded once, silently, from the same point and queue', () async {
      await playAt(const Duration(minutes: 3));

      native().failStream();
      await settle();

      expect(service.failure, isNull, reason: 'a brief drop shows no banner');
      expect(native().loads, hasLength(2), reason: 'one silent reload');
      final reload = native().loads.last;
      expectNear(reload.initialPosition, const Duration(minutes: 3));
      expect(reload.initialIndex, 1, reason: 'same queue window');
      expect(service.currentSermon?.id, 's2');
      expect(native().playing, isTrue);
    });

    test('while the reload runs, the player shows where it stopped, not '
        '0:00', () async {
      await playAt(const Duration(minutes: 3));
      final shown = <Duration>[];
      final sub = service.positionStream.listen(shown.add);
      addTearDown(sub.cancel);
      final gate = Completer<void>();
      platform.holdNextLoad = gate.future;

      native().failStream();
      await settle();
      expect(native().loads, hasLength(2), reason: 'reload held open');
      expectNear(service.position, const Duration(minutes: 3));
      expect(
        shown.where((p) => p < const Duration(minutes: 2)),
        isEmpty,
        reason: 'no flash back to the start',
      );

      gate.complete();
      await until(() => !service.recovering);
      expectNear(service.position, const Duration(minutes: 3));
    });

    test('a failed reload pauses (Play shows) and reports; Retry resumes '
        'from where it stopped', () async {
      // One attempt, so the first failed reload is the last.
      AudioPlayerService.recoveryBackoff = const [Duration.zero];
      addTearDown(() => AudioPlayerService.recoveryBackoff = defaultBackoff);
      await playAt(const Duration(minutes: 3));

      // Android's fatal error: ExoPlayer idles while the flag says playing.
      // The failed reload tears the native player down before reporting.
      final reported = service.failureStream
          .firstWhere((failure) => failure != null)
          .timeout(const Duration(seconds: 2));
      platform.failNextLoad = true;
      native().failStream(idle: true);
      await reported;
      await settle();

      expect(service.failure?.sermonId, 's2');
      expect(
        service.failure?.message,
        startsWith('Playback stopped unexpectedly'),
      );
      expect(await playingFlag(), isFalse, reason: 'Play, not Pause');
      expectNear(
        PlaybackHistory(cache).savedPosition(library[1]),
        const Duration(minutes: 3),
      );

      expect(await service.retry(), isTrue);
      await settle();
      expectNear(
        native().loads.last.initialPosition,
        const Duration(minutes: 3),
      );
      expect(service.failure, isNull);
      expect(native().playing, isTrue);
    });

    test(
      'a reload that fails is tried again after a pause, and the message '
      'carries on from where it dropped (a Wi-Fi to mobile handover)',
      () async {
        AudioPlayerService.recoveryBackoff = const [
          Duration.zero,
          Duration(milliseconds: 20),
        ];
        addTearDown(() => AudioPlayerService.recoveryBackoff = defaultBackoff);
        await playAt(const Duration(minutes: 3));

        platform.failNextLoad = true;
        native().failStream(idle: true);
        await settle();
        expect(service.recovering, isTrue, reason: 'waiting to try again');
        expect(service.failure, isNull);

        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(service.recovering, isFalse);
        expect(
          service.failure,
          isNull,
          reason: 'no banner for a ridden-out drop',
        );
        expect(
          platform.allLoads,
          hasLength(3),
          reason: 'play, failed reload, reload',
        );
        expectNear(
          native().loads.last.initialPosition,
          const Duration(minutes: 3),
        );
        expect(native().playing, isTrue);
        expectNear(
          PlaybackHistory(cache).savedPosition(library[1]),
          const Duration(minutes: 3),
        );
      },
    );

    test('Pause while a drop is being recovered calls the recovery off, and '
        'Play picks up from where it dropped', () async {
      AudioPlayerService.recoveryBackoff = const [
        Duration.zero,
        Duration(milliseconds: 20),
      ];
      addTearDown(() => AudioPlayerService.recoveryBackoff = defaultBackoff);
      await playAt(const Duration(minutes: 3));

      platform.failNextLoad = true;
      native().failStream(idle: true);
      await settle();
      expect(service.recovering, isTrue);

      await service.pause();
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(service.recovering, isFalse);
      expect(
        platform.allLoads,
        hasLength(2),
        reason: 'play, failed reload; none after Pause',
      );
      expect(await playingFlag(), isFalse);
      expect(service.failure, isNull);

      await service.resume();
      await settle();
      expectNear(
        native().loads.last.initialPosition,
        const Duration(minutes: 3),
      );
      expect(native().playing, isTrue);
    });

    test('a second drop before the reload proves itself pauses and reports '
        'instead of retrying again', () async {
      await playAt(const Duration(minutes: 3));
      native().failStream();
      // The silent reload has finished and playback is back. (The fake,
      // like just_audio on Android, keeps `playing` set through a drop, so
      // the engine's own recovering flag is what says the reload is done.)
      await until(() => native().loads.length == 2 && !service.recovering);

      final reported = service.failureStream
          .firstWhere((failure) => failure != null)
          .timeout(const Duration(seconds: 10));
      native().failStream();
      await reported;

      expect(native().loads, hasLength(2), reason: 'retried only once');
      expect(service.failure?.sermonId, 's2');
      expect(await playingFlag(), isFalse);
    });

    test('just_audio\'s "Connection aborted" (code 10000000) is not a '
        'failure', () async {
      await playAt(const Duration(minutes: 3));

      native().failStream(code: 10000000);
      await settle();

      expect(service.failure, isNull);
      expect(native().loads, hasLength(1), reason: 'nothing to recover');
      expect(native().playing, isTrue);
    });
  });

  group('interruptions (a call, an alarm, a message chime)', () {
    late StreamController<AudioInterruptionEvent> interruptions;
    late StreamController<void> noisy;

    setUp(() async {
      await service.dispose();
      interruptions = StreamController<AudioInterruptionEvent>.broadcast();
      noisy = StreamController<void>.broadcast();
      service = AudioPlayerService(
        cache,
        interruptions: interruptions.stream,
        becomingNoisy: noisy.stream,
      );
      await settle();
    });

    tearDown(() async {
      await interruptions.close();
      await noisy.close();
    });

    Future<void> interrupt({
      required bool begin,
      AudioInterruptionType type = AudioInterruptionType.pause,
    }) async {
      interruptions.add(AudioInterruptionEvent(begin, type));
      await settle();
    }

    test('pauses for as long as it lasts, then hands playback back; the '
        'engine says "interrupted" meanwhile', () async {
      await service.play(library[0]);
      await settle();

      await interrupt(begin: true);
      expect(native().playing, isFalse);
      expect(service.interrupted, isTrue);

      await interrupt(begin: false);
      expect(native().playing, isTrue);
      expect(service.interrupted, isFalse);
    });

    test('another app taking the sound for good is a real pause', () async {
      await service.play(library[0]);
      await settle();

      await interrupt(begin: true, type: AudioInterruptionType.unknown);
      expect(native().playing, isFalse);
      expect(service.interrupted, isFalse);

      await interrupt(begin: false, type: AudioInterruptionType.unknown);
      expect(native().playing, isFalse, reason: 'nothing hands it back');
    });

    test('pausing during an interruption keeps it paused afterwards', () async {
      await service.play(library[0]);
      await settle();
      await interrupt(begin: true);

      await service.pause();
      expect(service.interrupted, isFalse);

      await interrupt(begin: false);
      expect(native().playing, isFalse);
    });

    test('an interruption while paused changes nothing', () async {
      await service.play(library[0]);
      await settle();
      await service.pause();
      await settle();

      await interrupt(begin: true);
      expect(service.interrupted, isFalse);
      await interrupt(begin: false);
      expect(native().playing, isFalse);
    });

    test('unplugging headphones pauses for real', () async {
      await service.play(library[0]);
      await settle();

      noisy.add(null);
      await settle();
      expect(native().playing, isFalse);
      expect(service.interrupted, isFalse);
    });
  });

  test('every start and resume re-applies the speech audio session, so '
      'the Home wall video\'s mixWithOthers cannot keep it', () async {
    final configured = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.ryanheise.audio_session'),
          (call) async {
            if (call.method == 'setConfiguration') configured.add(call);
            return null;
          },
        );
    await settle();
    configured.clear();

    await service.play(library[0]);
    await settle();
    expect(configured, hasLength(1), reason: 'before the first play');

    await service.pause();
    await settle();
    await service.resume();
    await settle();
    expect(configured, hasLength(2), reason: 'again before resuming');

    final args = configured.last.arguments as List<Object?>;
    expect(
      args.single,
      const AudioSessionConfiguration.speech().toJson(),
      reason: 'the speech configuration, without mixWithOthers',
    );
    expect(native().playing, isTrue);
  });

  test('only the load that wins is recorded as recently played', () async {
    final first = service.play(library[0]);
    final second = service.play(library[1]);
    final results = await Future.wait([first, second]);

    expect(results, [isFalse, isTrue]);
    expect(cache.getRecentlyPlayed(), ['s2']);
    final snapshots = PlaybackHistory(cache).snapshots();
    expect(snapshots.map((s) => s.id), [
      's2',
    ], reason: 'snapshot lets the recent entry resolve before hydration');
  });

  test('startAt wins over the saved resume point', () async {
    cache.cachePlaybackPosition(
      's1',
      const Duration(minutes: 9).inMilliseconds,
    );

    await service.play(library[0], startAt: const Duration(minutes: 4));

    expect(native().loads.single.initialPosition, const Duration(minutes: 4));
  });

  test(
    'without startAt the shared resume point (canonical key) is used',
    () async {
      final withVideo = sermon(7, videoId: 'vid7');
      // Saved by the VIDEO engine under the canonical key only.
      cache.cachePlaybackPosition(
        'yt_vid7',
        const Duration(minutes: 12).inMilliseconds,
      );

      await service.play(withVideo);

      expect(
        native().loads.single.initialPosition,
        const Duration(minutes: 12),
      );
    },
  );

  test('re-playing the message on air attaches instead of reloading', () async {
    await service.play(library[0]);
    await settle();
    await service.pause();
    await settle();

    final again = await service.play(library[0]);
    await settle();

    expect(again, isTrue);
    expect(native().loads, hasLength(1), reason: 'no second load');
    expect(native().playing, isTrue, reason: 'paused playback resumes');
  });

  group('a request aimed at a message still loading', () {
    // just_audio drops seeks while loading, so these used to land nowhere.

    /// Starts [target] with its load held open on an already-active native
    /// player (the first activation is serialised by just_audio itself).
    Future<(Future<bool>, Completer<void>)> loadHeld(Sermon target) async {
      await service.play(library[4]);
      await settle();
      final gate = Completer<void>();
      platform.holdNextLoad = gate.future;
      final pending = service.play(target, queue: library);
      await settle();
      expect(native().loads, hasLength(2), reason: 'second load still held');
      return (pending, gate);
    }

    test('startAt reloads at that point instead of being dropped', () async {
      final (first, gate) = await loadHeld(library[1]);

      final started = await service.play(
        library[1],
        startAt: const Duration(minutes: 5),
        queue: library,
      );
      gate.complete();
      await first;
      await settle();

      expect(started, isTrue);
      expect(native().loads, hasLength(3), reason: 'a fresh load, not a seek');
      expect(native().loads.last.initialPosition, const Duration(minutes: 5));
      expect(native().position, const Duration(minutes: 5));
    });

    test('Next moves to the next message', () async {
      final (first, gate) = await loadHeld(library[1]);

      await service.skipToNext();
      gate.complete();
      await first;
      await settle();

      expect(service.currentSermon?.id, 's3');
      expect(service.queue!.index, 2);
      final window =
          native().loads.last.audioSourceMessage
              as ConcatenatingAudioSourceMessage;
      expect(
        (window.children[native().index!] as UriAudioSourceMessage).uri,
        library[2].audioUrl,
      );
    });
  });

  test(
    'queue loads a window around the message, Next moves and extends it',
    () async {
      await service.play(library[1], queue: library);
      await settle();

      final load = native().loads.single;
      final window = load.audioSourceMessage as ConcatenatingAudioSourceMessage;
      expect(window.children, hasLength(3), reason: 's1, s2, s3');
      expect(load.initialIndex, 1);
      expect(service.queue!.index, 1);

      await service.skipToNext();
      await settle();

      expect(native().seeks.last.index, 2);
      expect(service.currentSermon?.id, 's3');
      expect(service.queue!.index, 2);
      expect(native().length, 4, reason: 's4 appended so Next stays live');
      expect(cache.getRecentlyPlayed().first, 's3');
    },
  );

  test('Previous restarts past 3 s, steps back within 3 s', () async {
    await service.play(library[2], queue: library);
    await settle();

    await service.seek(const Duration(seconds: 40));
    await settle();
    await service.skipToPrevious();
    await settle();
    expect(service.currentSermon?.id, 's3', reason: 'restart, same message');
    expect(native().position, Duration.zero);

    await service.skipToPrevious();
    await settle();
    expect(service.currentSermon?.id, 's2', reason: 'within 3 s: step back');
  });

  test(
    'Next is a no-op on the last message; Previous at the first, at 0:00',
    () async {
      await service.play(library.last, queue: library);
      await settle();
      final seeksBefore = native().seeks.length;
      await service.skipToNext();
      await settle();
      expect(native().seeks.length, seeksBefore);
      expect(service.currentSermon?.id, 's5');

      await service.play(library.first, queue: library);
      await settle();
      final seeksAtStart = native().seeks.length;
      await service.skipToPrevious();
      await settle();
      expect(native().seeks.length, seeksAtStart);
      expect(service.currentSermon?.id, 's1');
    },
  );

  test('resume after the message finished starts it over', () async {
    await service.play(library[0]);
    await settle();
    native().complete();
    await settle();

    await service.resume();
    await settle();

    expect(native().seeks.last.position, Duration.zero);
    expect(native().playing, isTrue);
    expect(PlaybackHistory(cache).savedPosition(library[0]), Duration.zero);
  });

  group('moving between messages', () {
    const end = FakeAudioPlatformPlayer.itemDuration;

    /// just_audio extrapolates a playing position from the last event.
    void expectNear(Duration actual, Duration expected) =>
        expect(actual.inMilliseconds, closeTo(expected.inMilliseconds, 1000));

    Future<void> playFirstAt(Duration at) async {
      await service.play(library[0], queue: library);
      await settle();
      await native().seek(SeekRequest(position: at));
      await settle();
    }

    test('starting another message from the list keeps the first one\'s '
        'place, and Continue listening shows it', () async {
      await playFirstAt(const Duration(minutes: 7));

      // A fresh load of s2's window: just_audio reads the source swap as an
      // auto-advance off s1, which used to mark s1 finished at 0:00.
      await service.play(library[1], queue: library);
      await settle();

      final history = PlaybackHistory(cache);
      expectNear(history.savedPosition(library[0]), const Duration(minutes: 7));
      expect(history.progressOf(library[0]), isNot(isA<Finished>()));
      final resume = history.lastUnfinished();
      expect(resume?.sermon.id, 's1', reason: 's2 has not really started');
      expectNear(resume!.position, const Duration(minutes: 7));
    });

    test('Next mid-message keeps its place', () async {
      await playFirstAt(const Duration(minutes: 7));

      await service.skipToNext();
      await settle();

      expect(service.currentSermon?.id, 's2');
      final history = PlaybackHistory(cache);
      expectNear(history.savedPosition(library[0]), const Duration(minutes: 7));
      expect(history.progressOf(library[0]), isNot(isA<Finished>()));
    });

    test('Next within the last 30 s marks it finished', () async {
      await playFirstAt(end - const Duration(seconds: 20));

      await service.skipToNext();
      await settle();

      final history = PlaybackHistory(cache);
      expect(history.progressOf(library[0]), isA<Finished>());
      expect(history.savedPosition(library[0]), Duration.zero);
    });

    test('playing to the end marks it finished', () async {
      await service.play(library[0]);
      await settle();
      await native().seek(SeekRequest(position: const Duration(minutes: 7)));
      await settle();

      native().complete();
      await settle();

      final history = PlaybackHistory(cache);
      expect(history.progressOf(library[0]), isA<Finished>());
      expect(history.savedPosition(library[0]), Duration.zero);
    });

    test('a stream that ends far short keeps the place, stays in History '
        'and plays on from there', () async {
      await service.play(library[0]);
      await settle();
      const cut = Duration(minutes: 22);
      native().complete(at: cut);
      await settle();

      final history = PlaybackHistory(cache);
      expectNear(history.savedPosition(library[0]), cut);
      expect(history.progressOf(library[0]), isA<InProgress>());
      expect(history.lastUnfinished()?.sermon.id, 's1');

      await service.resume();
      await settle();
      expectNear(native().loads.last.initialPosition!, cut);
      expect(native().playing, isTrue);

      // It ends there again: that is the end, whatever length was given.
      native().complete(at: cut);
      await settle();
      expect(history.progressOf(library[0]), isA<Finished>());
    });

    test('closed twice by one swipe of the media card, it still comes back '
        'on return', () async {
      await service.play(library[0]);
      await settle();
      await service.pause();
      await settle();

      // Samsung stops the session, then reports the notification removed.
      await service.closeFromPhone();
      await service.closeFromPhone();
      expect(service.currentSermon, isNull);
      expect(service.closedFromPhone, isTrue);
    });

    test('pausing after a stream ended far short keeps the place', () async {
      await service.play(library[0]);
      await settle();
      const cut = Duration(minutes: 22);
      native().complete(at: cut);
      await settle();

      // A tap, a call or headphones unplugged: the same ending, told again.
      await service.pause();
      await settle();

      final history = PlaybackHistory(cache);
      expectNear(history.savedPosition(library[0]), cut);
      expect(history.progressOf(library[0]), isA<InProgress>());

      await service.resume();
      await settle();
      expectNear(native().loads.last.initialPosition!, cut);
    });

    test('advancing on its own off the end marks it finished and opens the '
        'next message', () async {
      await playFirstAt(end - const Duration(seconds: 1));

      // The native player moves to the next item by itself.
      await native().seek(SeekRequest(position: Duration.zero, index: 1));
      await settle();

      expect(service.currentSermon?.id, 's2');
      expect(PlaybackHistory(cache).progressOf(library[0]), isA<Finished>());
    });

    test('the engine dropping a message mid-way (iOS skips a failed stream) '
        'reloads that message where it stopped instead of moving on', () async {
      await playFirstAt(const Duration(minutes: 7));

      // AVQueuePlayer drops the failed item and starts the next one; just_audio
      // reports only the new index.
      await native().seek(SeekRequest(position: Duration.zero, index: 1));
      await settle();

      expect(service.currentSermon?.id, 's1', reason: 'stays on s1');
      expect(native().loads, hasLength(2), reason: 'one silent reload');
      expect(native().loads.last.initialIndex, 0);
      expectNear(
        native().loads.last.initialPosition!,
        const Duration(minutes: 7),
      );
      final history = PlaybackHistory(cache);
      expect(history.progressOf(library[0]), isNot(isA<Finished>()));
      expect(service.failure, isNull);
      expect(native().playing, isTrue);
    });
  });

  group('a stream that stalls mid-playback', () {
    setUp(
      () => AudioPlayerService.stallTimeout = const Duration(milliseconds: 50),
    );
    tearDown(
      () => AudioPlayerService.stallTimeout = const Duration(seconds: 20),
    );

    Future<void> playAt(Duration at) async {
      await service.play(library[1], queue: library);
      await settle();
      await native().seek(SeekRequest(position: at));
      await settle();
    }

    test(
      'is reloaded from the same point once it has buffered too long',
      () async {
        await playAt(const Duration(minutes: 4));

        native().stall();
        await Future<void>.delayed(const Duration(milliseconds: 120));

        expect(
          native().loads,
          hasLength(2),
          reason: 'reloaded, not left loading',
        );
        expect(native().loads.last.initialPosition?.inSeconds, closeTo(240, 1));
        expect(service.currentSermon?.id, 's2');
      },
    );

    test('a short rebuffer is left alone', () async {
      await playAt(const Duration(minutes: 4));

      native()
        ..stall()
        ..recover();
      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(native().loads, hasLength(1));
    });
  });

  test('the Wi-Fi lock is held while a stream plays and through a recovery, '
      'released on pause, and never taken for a downloaded file', () async {
    final held = <bool>[];
    final lock = PlaybackNetworkLock((h) async => held.add(h));
    final downloaded = library[3];
    await service.dispose();
    service = AudioPlayerService(
      cache,
      networkLock: lock,
      localAudio: (s) =>
          s.id == downloaded.id ? Uri.file('/downloads/s4.mp3') : null,
    );

    await service.play(library[1], queue: library);
    await settle();
    expect(lock.held, isTrue, reason: 'streaming');

    native().failStream(idle: true);
    await settle();
    expect(lock.held, isTrue, reason: 'kept through the silent reload');

    await service.pause();
    await settle();
    expect(lock.held, isFalse, reason: 'paused');

    await service.play(downloaded, queue: library);
    await settle();
    expect(native().playing, isTrue);
    expect(lock.held, isFalse, reason: 'a local file needs no network');
    expect(held, isNot(contains(isNull)));
  });

  test('speed persists across service instances', () async {
    await service.setSpeed(1.5);
    expect(
      cache.getPreference<Object?>(AudioPlayerService.speedPreferenceKey, null),
      1.5,
    );

    final next = AudioPlayerService(cache);
    addTearDown(next.dispose);
    await settle();
    expect(next.speed, 1.5);
  });

  test('Repeat sets loop-one on the engine', () async {
    await service.play(library[0]);
    await service.setRepeatOne(true);
    await settle();
    expect(native().loopMode, LoopModeMessage.one);
    expect(service.repeatOne, isTrue);
  });
}
