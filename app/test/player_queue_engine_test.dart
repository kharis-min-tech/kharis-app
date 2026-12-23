import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/features/player/data/audio_player_service.dart';
import 'package:kharis_app/shared/models/sermon.dart';

import 'support/fake_cache_service.dart';
import 'support/fake_just_audio_platform.dart';

/// Play next, Add to queue, Remove and Move on the REAL engine: the queue
/// changes, the native window follows it, and the message on air is never
/// reloaded.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Sermon sermon(int n) => Sermon(
    id: 's$n',
    title: 'Message $n',
    speaker: 'Pastor A',
    audioUrl: 'https://cdn.example/s$n.mp3',
  );
  final library = [for (var n = 1; n <= 5; n++) sermon(n)];
  final extra = sermon(9);

  late FakeJustAudioPlatform platform;
  late AudioPlayerService service;

  FakeAudioPlatformPlayer native() => platform.player!;
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 5));
  List<String> queueIds() => [for (final s in service.queue!.items) s.id];

  setUp(() {
    platform = FakeJustAudioPlatform.install();
    service = AudioPlayerService(FakeCacheService());
  });

  tearDown(() => service.dispose());

  /// s2 playing out of s1..s5; the native window is s1, s2, s3.
  Future<void> playSecond() async {
    await service.play(library[1], queue: library);
    await settle();
    expect(service.nativeWindow, ['s1', 's2', 's3']);
  }

  void expectOnAirUntouched() {
    expect(native().loads, hasLength(1), reason: 'never reloaded');
    expect(service.currentSermon?.id, 's2');
    expect(service.nativeWindow[native().index!], 's2');
  }

  test('Play next goes straight after the message playing, and the native '
      'player can advance into it', () async {
    await playSecond();

    expect(await service.playNext(extra), isTrue);
    await settle();

    expect(queueIds(), ['s1', 's2', 's9', 's3', 's4', 's5']);
    expect(service.nativeWindow, ['s1', 's2', 's9']);
    expectOnAirUntouched();

    await service.skipToNext();
    await settle();
    expect(service.currentSermon?.id, 's9');
  });

  test('Add to queue goes before the rest of the list, so it is lined up '
      'next', () async {
    await playSecond();

    await service.addToQueue(extra);
    await settle();

    expect(queueIds(), ['s1', 's2', 's9', 's3', 's4', 's5']);
    expect(service.nativeWindow, ['s1', 's2', 's9']);
    expectOnAirUntouched();
  });

  test('Undo puts the queue back as it was', () async {
    await playSecond();
    final before = service.queue!;

    await service.addToQueue(library[4]);
    await service.undoAdd(library[4], before);
    await settle();

    expect(service.queue, before);
    expect(service.nativeWindow, ['s1', 's2', 's3']);
    expectOnAirUntouched();
  });

  test('Undo after playback moved on only takes the message off', () async {
    await playSecond();
    final before = service.queue!;
    await service.playNext(sermon(8));
    await service.addToQueue(extra);
    await service.skipToNext();
    await settle();

    await service.undoAdd(extra, before);

    expect(service.currentSermon?.id, 's8');
    expect(queueIds(), ['s1', 's2', 's8', 's3', 's4', 's5']);
  });

  test('playing something else keeps what the member added, next', () async {
    await playSecond();
    await service.addToQueue(extra);

    await service.play(sermon(20), queue: [sermon(20), sermon(21)]);
    await settle();

    expect(queueIds(), ['s20', 's9', 's21']);
    expect([for (final s in service.queue!.yours) s.id], ['s9']);
    expect(service.nativeWindow, ['s20', 's9']);
  });

  test('a message tapped past Your queue plays with it still next', () async {
    await playSecond();
    await service.addToQueue(extra);
    await settle();

    // s1 [s2] (s9) s3 s4 s5: tap s4.
    await service.skipToQueueItem(4);
    await settle();

    expect(service.currentSermon?.id, 's4');
    expect([for (final s in service.queue!.yours) s.id], ['s9']);
    expect([for (final s in service.queue!.rest) s.id], ['s5']);
    expect(service.nativeWindow[native().index!], 's4');
    expect(service.nativeWindow.last, 's9');
  });

  test('removing the next message swaps in the one after it', () async {
    await playSecond();

    await service.removeFromQueue(2);
    await settle();

    expect(queueIds(), ['s1', 's2', 's4', 's5']);
    expect(service.nativeWindow, ['s1', 's2', 's4']);
    expectOnAirUntouched();
  });

  test('the message playing cannot be removed', () async {
    await playSecond();
    final before = service.queue;

    await service.removeFromQueue(1);

    expect(service.queue, same(before));
  });

  test('moving a message up to next puts it in the window', () async {
    await playSecond();

    await service.moveInQueue(4, 2);
    await settle();

    expect(queueIds(), ['s1', 's2', 's5', 's3', 's4']);
    expect(service.nativeWindow, ['s1', 's2', 's5']);
    expectOnAirUntouched();
  });

  test('Clear empties Your queue, or the rest of the list', () async {
    await playSecond();
    await service.addToQueue(extra);

    await service.clearYours();
    await settle();
    expect(queueIds(), ['s1', 's2', 's3', 's4', 's5']);
    expect(service.nativeWindow, ['s1', 's2', 's3']);

    await service.clearRest();
    await settle();
    expect(queueIds(), ['s1', 's2']);
    expect(service.nativeWindow, ['s1', 's2']);
    expectOnAirUntouched();
  });

  test('a tapped queue entry plays, the queue kept as it was', () async {
    await playSecond();

    await service.skipToQueueItem(3);
    await settle();

    expect(service.currentSermon?.id, 's4');
    expect(service.queue!.index, 3);
    expect(queueIds(), ['s1', 's2', 's3', 's4', 's5']);
    expect(service.nativeWindow[native().index!], 's4');
  });

  test('every edit is announced on the queue stream', () async {
    await playSecond();
    final seen = <List<String>>[];
    final sub = service.queueStream.listen(
      (q) => seen.add([for (final s in q!.items) s.id]),
    );

    await service.playNext(extra);
    await service.removeFromQueue(3);
    await settle();
    await sub.cancel();

    expect(seen, [
      ['s1', 's2', 's9', 's3', 's4', 's5'],
      ['s1', 's2', 's9', 's4', 's5'],
    ]);
  });

  test('an edit made while a message loads reaches the window once it '
      'lands', () async {
    await service.play(library[4]);
    await settle();
    final gate = Completer<void>();
    platform.holdNextLoad = gate.future;
    final pending = service.play(library[1], queue: library);
    await settle();

    await service.playNext(extra);
    gate.complete();
    expect(await pending, isTrue);
    await settle();

    expect(queueIds(), ['s1', 's2', 's9', 's3', 's4', 's5']);
    expect(service.nativeWindow, ['s1', 's2', 's9']);
  });

  test('with nothing loaded, Add to queue loads the message paused', () async {
    expect(await service.addToQueue(extra), isTrue);
    await settle();

    expect(service.currentSermon?.id, 's9');
    expect(queueIds(), ['s9']);
    expect(native().playing, isFalse);
  });

  group('Autoplay', () {
    /// Offers s20, s21, s22… in turn, skipping what is queued or declined.
    Sermon? pickNext(PlaybackQueue queue, Set<String> declined) {
      final queued = {for (final s in queue.items) s.id};
      return [for (var n = 20; n < 25; n++) sermon(n)]
          .where((s) => !queued.contains(s.id) && !declined.contains(s.id))
          .firstOrNull;
    }

    setUp(() async {
      await service.dispose();
      platform = FakeJustAudioPlatform.install();
      service = AudioPlayerService(FakeCacheService(), pickNext: pickNext);
    });

    test('is on by default: one message after everything else', () async {
      expect(service.autoplay, isTrue);
      await playSecond();
      expect(service.queue!.pick?.id, 's20');
      expect([for (final s in service.queue!.rest) s.id], ['s3', 's4', 's5']);
    });

    test('a message on its own rolls on to the pick, then another', () async {
      await service.play(extra);
      await settle();
      expect(service.nativeWindow, ['s9', 's20']);

      await service.skipToNext();
      await settle();
      expect(service.currentSermon?.id, 's20');
      expect(service.queue!.pick?.id, 's21');
      expect(service.nativeWindow, ['s9', 's20', 's21']);
    });

    test('a pick taken off the queue is not offered again', () async {
      await service.play(extra);
      await service.removeFromQueue(1);
      expect(service.queue!.pick?.id, 's21');
      await service.removeFromQueue(1);
      expect(service.queue!.pick?.id, 's22');
    });

    test('off: no pick, and playback stops at the end of the queue', () async {
      await service.play(extra);
      await settle();

      await service.setAutoplay(false);
      await settle();
      expect(queueIds(), ['s9']);
      expect(service.nativeWindow, ['s9']);

      await service.setAutoplay(true);
      await settle();
      expect(service.nativeWindow, ['s9', 's20']);
      expect(native().loads, hasLength(1), reason: 'never reloaded');
    });

    test(
      'off: the rest of the series, and what was added, still play',
      () async {
        await playSecond();
        await service.setAutoplay(false);
        await service.playNext(extra);
        await settle();

        expect(queueIds(), ['s1', 's2', 's9', 's3', 's4', 's5']);
        expect(service.nativeWindow, ['s1', 's2', 's9']);
      },
    );

    test('a library that loads later still gives it one', () async {
      await settle();
      await service.dispose();
      platform = FakeJustAudioPlatform.install();
      var library = <Sermon>[];
      service = AudioPlayerService(
        FakeCacheService(),
        pickNext: (_, _) => library.firstOrNull,
      );
      await service.play(extra);
      expect(service.queue!.pick, isNull);

      library = [sermon(20)];
      await service.refreshPick();
      await settle();
      expect(service.nativeWindow, ['s9', 's20']);
    });

    test('is remembered across launches', () async {
      final cache = FakeCacheService();
      final first = AudioPlayerService(cache);
      await first.setAutoplay(false);
      await settle();
      await first.dispose();

      final second = AudioPlayerService(cache);
      expect(second.autoplay, isFalse);
      await settle();
      await second.dispose();
    });

    test('changes are announced', () async {
      final seen = <bool>[];
      final sub = service.autoplayStream.listen(seen.add);
      await service.setAutoplay(false);
      await service.setAutoplay(false);
      await service.setAutoplay(true);
      await settle();
      await sub.cancel();
      expect(seen, [false, true]);
    });
  });

  group('the queue between visits', () {
    late FakeCacheService cache;

    /// Plays [target] out of [list] on a first "visit" over [cache], then
    /// closes that engine the way the app closing does.
    Future<void> firstVisit(
      Sermon target,
      List<Sermon> list, [
      Future<void> Function(AudioPlayerService first)? then,
    ]) async {
      await service.dispose();
      cache = FakeCacheService();
      final first = AudioPlayerService(cache);
      await first.play(target, queue: list);
      await settle();
      await then?.call(first);
      await settle();
      await first.dispose();
      platform = FakeJustAudioPlatform.install();
      service = AudioPlayerService(cache);
    }

    test('the mini player comes back with the queue it was in, edits '
        'included', () async {
      await firstVisit(library[1], library, (first) => first.playNext(extra));

      await service.loadPaused(library[1]);
      await settle();

      expect(queueIds(), ['s1', 's2', 's9', 's3', 's4', 's5']);
      expect(service.queue!.index, 1);
      expect(native().playing, isFalse, reason: 'restored paused');
      expect(service.nativeWindow, ['s1', 's2', 's9']);
    });

    test('it comes back knowing what the member added and what the rest is '
        'the rest of', () async {
      await firstVisit(library[1], library, (first) async {
        await first.play(library[1], queue: library, title: 'Grace');
        await first.playNext(extra);
      });

      await service.loadPaused(library[1]);

      expect([for (final s in service.queue!.yours) s.id], ['s9']);
      expect(service.queue!.title, 'Grace');
    });

    test(
      'a queue saved before that, the whole library, is left behind',
      () async {
        await firstVisit(library[1], library);
        final saved = Map<String, dynamic>.from(
          cache.getPreference<Object?>(
                AudioPlayerService.queuePreferenceKey,
                null,
              )!
              as Map,
        )..remove('queued');
        cache.cachePreference(AudioPlayerService.queuePreferenceKey, saved);

        await service.loadPaused(library[1]);

        expect(queueIds(), ['s2']);
      },
    );

    test('restoring a different message starts a queue of its own', () async {
      await firstVisit(library[1], library);

      await service.loadPaused(library[3]);
      await settle();

      expect(queueIds(), ['s4']);
    });

    test(
      'a long queue is kept to 20 before and 80 after the message',
      () async {
        final archive = [for (var n = 1; n <= 150; n++) sermon(n)];
        await firstVisit(archive[30], archive);

        await service.loadPaused(archive[30]);
        await settle();

        expect(service.queue!.items, hasLength(101));
        expect(service.queue!.index, 20);
        expect(service.queue!.items.first.id, 's11');
        expect(service.queue!.items.last.id, 's111');
      },
    );

    test('closing the player keeps the saved queue for next time', () async {
      await firstVisit(library[1], library, (first) => first.stop());

      await service.loadPaused(library[1]);
      await settle();

      expect(queueIds(), ['s1', 's2', 's3', 's4', 's5']);
    });
  });

  test('a message with no audio cannot join the audio queue', () async {
    await playSecond();
    const videoOnly = Sermon(
      id: 'v1',
      title: 'Video only',
      speaker: 'Pastor A',
      audioUrl: '',
      videoId: 'abc',
    );

    expect(await service.playNext(videoOnly), isFalse);
    expect(await service.addToQueue(videoOnly), isFalse);
    expect(queueIds(), ['s1', 's2', 's3', 's4', 's5']);
  });
}
