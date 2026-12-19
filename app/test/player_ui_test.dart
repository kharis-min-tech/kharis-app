import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' as just_audio;
import 'package:youtube_player_iframe/youtube_player_iframe.dart'
    show PlayerState, YoutubeError, YoutubePlayerValue;

import 'package:kharis_app/core/utils/share_sermon.dart';
import 'package:kharis_app/features/notes/data/note_repository.dart';
import 'package:kharis_app/features/notes/presentation/note_anchor.dart';
import 'package:kharis_app/features/notes/presentation/widgets/sermon_notes_sheet.dart';
import 'package:kharis_app/features/player/data/playback_history.dart';
import 'package:kharis_app/features/player/data/playback_queue.dart';
import 'package:kharis_app/features/player/presentation/screens/media_player_screen.dart';
import 'package:kharis_app/features/player/presentation/widgets/like_button.dart';
import 'package:kharis_app/features/player/presentation/widgets/mini_player.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_actions.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_controls.dart';
import 'package:kharis_app/features/player/presentation/widgets/queue_sheet.dart';
import 'package:kharis_app/features/playlists/data/playlist_repository.dart';
import 'package:kharis_app/features/playlists/presentation/screens/playlist_detail_screen.dart';
import 'package:kharis_app/features/playlists/providers/playlist_providers.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/shared/providers/notes_provider.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import 'support/fake_audio_player_service.dart';
import 'support/fake_cache_service.dart';

Sermon _sermon(int n, {bool audio = true, String? videoId, String? source}) =>
    Sermon(
      id: 's$n',
      title: 'Message $n',
      speaker: 'Pastor A',
      audioUrl: audio ? 'https://cdn.example/s$n.mp3' : '',
      videoId: videoId,
      source: source,
    );

final _library = [for (var n = 1; n <= 4; n++) _sermon(n)];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeAudioPlayerService audio;
  late FakeCacheService cache;

  setUp(() {
    audio = FakeAudioPlayerService();
    cache = FakeCacheService();
  });

  List<Override> overrides({
    List<Sermon> library = const [],
    List<Playlist> playlists = const [],
    Playlist? favorites,
  }) => [
    audioPlayerServiceProvider.overrideWithValue(audio),
    cacheServiceProvider.overrideWithValue(cache),
    sermonsProvider.overrideWith((ref) async => library),
    playlistsProvider.overrideWith((ref) => Stream.value(playlists)),
    favoritesProvider.overrideWith((ref) => Stream.value(favorites)),
    notesProvider.overrideWith((ref) => Stream.value(const <Note>[])),
  ];

  // ── Queue rules ─────────────────────────────────────────────────────────────

  group('PlaybackQueue (Spotify-style Previous / Next)', () {
    test('Previous restarts after 3 s, steps back within 3 s', () {
      final queue = PlaybackQueue.from(_library[1], _library);
      expect(
        queue.previousAction(const Duration(seconds: 4)),
        PreviousAction.restart,
      );
      expect(
        queue.previousAction(const Duration(seconds: 3)),
        PreviousAction.previousItem,
      );
      expect(queue.previous?.id, 's1');
      expect(queue.next?.id, 's3');
    });

    test('ends: nothing before the first, nothing after the last', () {
      final first = PlaybackQueue.from(_library.first, _library);
      expect(first.previousAction(Duration.zero), PreviousAction.none);
      expect(first.canGoPrevious(Duration.zero), isFalse);
      expect(
        first.previousAction(const Duration(seconds: 10)),
        PreviousAction.restart,
        reason: 'past 3 s the first message can still restart',
      );

      final last = PlaybackQueue.from(_library.last, _library);
      expect(last.hasNext, isFalse);
      expect(last.next, isNull);
    });

    test('keeps only playable, unique entries; unknown sermon plays alone', () {
      final videoOnly = _sermon(9, audio: false, videoId: 'v9');
      final queue = PlaybackQueue.from(_library[1], [
        _library[0],
        videoOnly,
        _library[1],
        _library[1],
        _library[2],
      ]);
      expect(queue.items.map((s) => s.id), ['s1', 's2', 's3']);
      expect(queue.index, 1);

      final alone = PlaybackQueue.from(_sermon(42), _library);
      expect(alone.items.map((s) => s.id), ['s42']);
      expect(alone.hasNext || alone.hasPrevious, isFalse);
    });
  });

  // ── Transport controls ──────────────────────────────────────────────────────

  // Listening, Previous and Next live in the queue sheet's Now playing card.
  group('Previous / Next in the queue sheet', () {
    Future<void> pump(WidgetTester tester, {Widget? child}) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides(),
          child: MaterialApp(
            theme: KharisTheme.light(),
            home: Scaffold(body: Center(child: child ?? const QueueSheet())),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('Next walks the queue; Previous restarts or steps back', (
      tester,
    ) async {
      await audio.play(_library.first, queue: _library);
      await pump(tester);

      // First message at 0:00: Previous is disabled.
      await tester.tap(find.byKey(const Key('queue-previous')));
      expect(audio.previousCalls, 0);

      await tester.tap(find.byKey(const Key('queue-next')));
      await tester.pump();
      expect(audio.nextCalls, 1);
      expect(audio.current?.id, 's2');

      // Second message within 3 s: Previous steps back.
      await tester.tap(find.byKey(const Key('queue-previous')));
      await tester.pump();
      expect(audio.current?.id, 's1');
    });

    testWidgets('Next is disabled on the last message', (tester) async {
      await audio.play(_library.last, queue: _library);
      await pump(tester);

      await tester.tap(find.byKey(const Key('queue-next')));
      expect(audio.nextCalls, 0);
    });

    testWidgets('past 3 s Previous restarts even the first message', (
      tester,
    ) async {
      await audio.play(_library.first, queue: _library);
      await pump(tester);
      audio.positionValue = const Duration(seconds: 30);
      audio.positions.add(const Duration(seconds: 30));
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byKey(const Key('queue-previous')));
      await tester.pump();
      expect(audio.previousCalls, 1);
      expect(audio.seekCalls, [Duration.zero]);
      expect(audio.current?.id, 's1');
    });

    testWidgets('speed pill cycles and persists through the service', (
      tester,
    ) async {
      await audio.play(_library.first, queue: _library);
      await pump(tester, child: const PlayerControls());
      await tester.tap(find.text('1×'));
      expect(audio.speedCalls, [1.25]);
    });
  });

  testWidgets('the mini player offers Play over an idle engine that still '
      'says playing (Android fatal error), and Play resumes', (tester) async {
    await audio.play(_library.first);
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides(),
        child: MaterialApp(
          theme: KharisTheme.light(),
          home: const Scaffold(bottomNavigationBar: MiniPlayer()),
        ),
      ),
    );
    audio.playerStates.add(
      just_audio.PlayerState(true, just_audio.ProcessingState.ready),
    );
    // One pump delivers the event, the next rebuilds the bar.
    await tester.pump();
    await tester.pump();
    expect(find.bySemanticsLabel('Pause'), findsOneWidget);

    // Android's fatal error: ExoPlayer idles, the playing flag stays set.
    audio.playerStates.add(
      just_audio.PlayerState(true, just_audio.ProcessingState.idle),
    );
    await tester.pump();
    await tester.pump();
    expect(find.bySemanticsLabel('Pause'), findsNothing);
    expect(find.bySemanticsLabel('Play'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Play'));
    expect(audio.resumeCalls, 1);
    expect(audio.pauseCalls, 0);
  });

  // ── Engine handoff and video position ───────────────────────────────────────

  group('audio <-> video handoff', () {
    final both = _sermon(5, videoId: 'vid5');
    late StreamController<Duration> videoPositions;

    setUp(() {
      videoPositions = StreamController<Duration>.broadcast();
      MediaPlayerScreen.debugDisableVideoEngine = true;
      MediaPlayerScreen.debugLastVideoStart = null;
      MediaPlayerScreen.debugVideoNoteBinding = NoteTimelineBinding(
        position: videoPositions.stream,
        seek: (_) async {},
      );
    });

    tearDown(() async {
      MediaPlayerScreen.debugDisableVideoEngine = false;
      MediaPlayerScreen.debugVideoNoteBinding = null;
      await videoPositions.close();
    });

    Future<void> open(
      WidgetTester tester,
      MediaMode mode, {
      Sermon? sermon,
      List<Sermon>? queue,
      List<Sermon> library = const [],
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides(library: library),
          child: MaterialApp(
            theme: KharisTheme.light(),
            home: MediaPlayerScreen(
              sermon: sermon ?? both,
              mode: mode,
              queue: queue,
            ),
          ),
        ),
      );
      await tester.pump();
    }

    Future<void> tapChip(WidgetTester tester, String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    testWidgets('the page clamps: no rubber-band under the artwork', (
      tester,
    ) async {
      await open(tester, MediaMode.audio);
      final scroll = tester.widget<SingleChildScrollView>(
        find.byKey(const Key('player-scroll')),
      );
      expect(scroll.physics, isA<ClampingScrollPhysics>());
    });

    testWidgets('audio -> video starts the video at the live audio position', (
      tester,
    ) async {
      await audio.play(both);
      audio.positionValue = const Duration(minutes: 2);
      await open(tester, MediaMode.audio);

      await tapChip(tester, 'Watch');

      expect(MediaPlayerScreen.debugLastVideoStart, const Duration(minutes: 2));
      expect(audio.stopCalls, 1, reason: 'audio fully released for video');
    });

    testWidgets('video -> audio hands the video position to play(startAt:)', (
      tester,
    ) async {
      await open(tester, MediaMode.video);
      videoPositions.add(const Duration(minutes: 5, seconds: 15));
      await tester.pump();

      await tapChip(tester, 'Listen');

      final call = audio.calls.last;
      expect(call.sermon.id, both.id);
      expect(call.startAt, const Duration(minutes: 5, seconds: 15));
      expect(audio.seekCalls, isEmpty, reason: 'no trailing seek after load');
    });

    testWidgets('video picks up the saved point when audio was not last', (
      tester,
    ) async {
      PlaybackHistory(cache).savePosition(both, const Duration(minutes: 7));

      await open(tester, MediaMode.video);

      expect(MediaPlayerScreen.debugLastVideoStart, const Duration(minutes: 7));
    });

    testWidgets('video position persists on close and restores on reopen', (
      tester,
    ) async {
      await open(tester, MediaMode.video);
      videoPositions.add(const Duration(seconds: 20));
      await tester.pump();
      videoPositions.add(const Duration(seconds: 23));
      await tester.pump();

      // Close the player: dispose flushes the last position.
      await tester.pumpWidget(const SizedBox());

      expect(cache.positions['yt_vid5'], 23000, reason: 'canonical key');
      expect(cache.positions['s5'], 23000, reason: 'audio key, shared point');
      expect(cache.getRecentlyPlayed(), ['s5'], reason: 'video plays count');
      expect(PlaybackHistory(cache).snapshots().map((s) => s.id), ['s5']);

      await open(tester, MediaMode.video);
      expect(
        MediaPlayerScreen.debugLastVideoStart,
        const Duration(seconds: 23),
      );
    });

    group('full-service video (videoStart 8:07)', () {
      // Like API sermon 101897: the mp3 starts 487 s into the service video.
      final service = _sermon(
        7,
        videoId: 'vid7',
      ).copyWith(videoStart: const Duration(seconds: 487));

      testWidgets('a fresh video opens where the message begins', (
        tester,
      ) async {
        await open(tester, MediaMode.video, sermon: service);
        expect(
          MediaPlayerScreen.debugLastVideoStart,
          const Duration(minutes: 8, seconds: 7),
        );
      });

      testWidgets('audio 10:00 -> video opens at 18:07', (tester) async {
        await audio.play(service);
        audio.positionValue = const Duration(minutes: 10);
        await open(tester, MediaMode.audio, sermon: service);

        await tapChip(tester, 'Watch');

        expect(
          MediaPlayerScreen.debugLastVideoStart,
          const Duration(minutes: 18, seconds: 7),
        );
      });

      testWidgets('video 30:00 -> audio starts at 21:53', (tester) async {
        await open(tester, MediaMode.video, sermon: service);
        videoPositions.add(const Duration(minutes: 30));
        await tester.pump();

        await tapChip(tester, 'Listen');

        expect(
          audio.calls.last.startAt,
          const Duration(minutes: 21, seconds: 53),
        );
      });

      testWidgets(
        'video saves land on the audio timeline: resume, Continue listening '
        'and the next video open all agree',
        (tester) async {
          final timed = service.copyWith(duration: const Duration(minutes: 40));
          await open(tester, MediaMode.video, sermon: timed);
          videoPositions.add(const Duration(minutes: 30));
          await tester.pump();
          await tester.pumpWidget(const SizedBox());

          const audioPoint = Duration(minutes: 21, seconds: 53);
          final history = PlaybackHistory(cache);
          expect(cache.positions['s7'], audioPoint.inMilliseconds);
          expect(cache.positions['yt_vid7'], audioPoint.inMilliseconds);
          expect(history.resumePoint(timed), audioPoint);
          final unfinished = history.lastUnfinished();
          expect(unfinished?.position, audioPoint);
          expect(unfinished?.duration, const Duration(minutes: 40));

          await open(tester, MediaMode.video, sermon: timed);
          expect(
            MediaPlayerScreen.debugLastVideoStart,
            const Duration(minutes: 30),
          );
        },
      );

      testWidgets('a note taken in video is stamped on the audio timeline', (
        tester,
      ) async {
        await open(tester, MediaMode.video, sermon: service);
        final binding = tester
            .widget<PlayerActions>(find.byType(PlayerActions))
            .timeline!;
        final stamped = binding.position!.first;
        videoPositions.add(const Duration(minutes: 30));
        expect(await stamped, const Duration(minutes: 21, seconds: 53));
      });
    });

    testWidgets('a finished video is not written back by a later save', (
      tester,
    ) async {
      final values = StreamController<YoutubePlayerValue>.broadcast();
      MediaPlayerScreen.debugVideoValues = values.stream;
      addTearDown(() async {
        MediaPlayerScreen.debugVideoValues = null;
        await values.close();
      });
      // duration unknown (a CMS doc whose length fetch failed): the end
      // guard cannot catch a written-back final tick.
      await open(tester, MediaMode.video);
      videoPositions.add(const Duration(minutes: 39, seconds: 50));
      await tester.pump();
      values.add(YoutubePlayerValue(playerState: PlayerState.ended));
      await tester.pump();

      // Close: dispose flushes the video position.
      await tester.pumpWidget(const SizedBox());

      expect(cache.positions['s5'], 0);
      expect(PlaybackHistory(cache).lastUnfinished(), isNull);
    });

    testWidgets('Video stays tappable while the audio load is still running', (
      tester,
    ) async {
      final load = Completer<void>();
      audio.playGate = load.future;
      addTearDown(load.complete);
      await open(tester, MediaMode.video);
      expect(audio.stopCalls, 1);

      await tapChip(tester, 'Listen');
      expect(audio.calls, hasLength(1), reason: 'audio load in flight');
      MediaPlayerScreen.debugLastVideoStart = null;

      await tapChip(tester, 'Watch');

      expect(audio.stopCalls, 2, reason: 'switched back to video');
      expect(MediaPlayerScreen.debugLastVideoStart, isNotNull);
    });

    testWidgets(
      'a video variant switched to its audio twin keeps the launch queue',
      (tester) async {
        final twin = _sermon(2, videoId: 'v2');
        const variant = Sermon(
          id: 'yt_v2',
          title: 'Message 2',
          speaker: 'Pastor A',
          audioUrl: '',
          videoId: 'v2',
          source: 'youtube',
        );
        final videoOnly = _sermon(9, audio: false, videoId: 'v9');
        await open(
          tester,
          MediaMode.video,
          sermon: variant,
          queue: [_library[0], variant, videoOnly, _library[2]],
          library: [_library[0], twin, _library[2]],
        );
        await tester.pump();

        await tapChip(tester, 'Listen');

        final call = audio.calls.last;
        expect(call.sermon.id, 's2');
        expect(call.queue?.map((s) => s.id), ['s1', 's2', 's9', 's3']);
        expect(audio.queue?.previous?.id, 's1');
        expect(audio.queue?.next?.id, 's3');

        // Back to video and audio again: the video-only entry survived the
        // audio engine's filtered queue.
        await tapChip(tester, 'Watch');
        await tapChip(tester, 'Listen');
        expect(audio.calls.last.queue?.map((s) => s.id), [
          's1',
          's2',
          's9',
          's3',
        ]);
      },
    );

    testWidgets('a Play next made while listening survives Watch and back, '
        'and video-only entries keep their place', (tester) async {
      final videoOnly = _sermon(9, audio: false, videoId: 'v9');
      final launch = [_library[0], both, videoOnly, _library[2]];
      await audio.play(both, queue: launch);
      await open(tester, MediaMode.audio, queue: launch);

      await audio.playNext(_library[3]);
      await tester.pump();
      await tapChip(tester, 'Watch');
      await tapChip(tester, 'Listen');

      expect(audio.calls.last.queue?.map((s) => s.id), [
        's1',
        's5',
        's4',
        's9',
        's3',
      ]);
    });

    group('leaving the app while the video plays', () {
      late StreamController<YoutubePlayerValue> values;

      setUp(() {
        values = StreamController<YoutubePlayerValue>.broadcast();
        MediaPlayerScreen.debugVideoValues = values.stream;
      });

      tearDown(() async {
        MediaPlayerScreen.debugVideoValues = null;
        await values.close();
      });

      /// Drives the app lifecycle through [states]; the test ends back in
      /// the foreground whatever it left the binding in.
      Future<void> lifecycle(
        WidgetTester tester,
        List<AppLifecycleState> states,
      ) async {
        addTearDown(() {
          final binding = tester.binding;
          if (binding.lifecycleState == AppLifecycleState.hidden) {
            binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          }
          binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        });
        for (final state in states) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await tester.pump();
      }

      Future<void> playVideoAt(WidgetTester tester, Duration at) async {
        values.add(YoutubePlayerValue(playerState: PlayerState.playing));
        videoPositions.add(at);
        await tester.pump();
      }

      testWidgets('minimising hands the message to audio at the video '
          'position; back in the app it is in Audio mode, Video a tap '
          'away', (tester) async {
        await open(tester, MediaMode.video);
        await playVideoAt(tester, const Duration(minutes: 5, seconds: 15));

        await lifecycle(tester, [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
        ]);

        final call = audio.calls.single;
        expect(call.sermon.id, both.id);
        expect(call.startAt, const Duration(minutes: 5, seconds: 15));

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        MediaPlayerScreen.debugLastVideoStart = null;
        await tapChip(tester, 'Watch');
        expect(
          MediaPlayerScreen.debugLastVideoStart,
          const Duration(minutes: 5, seconds: 15),
          reason: 'audio mode, picking the video up where audio is',
        );
      });

      testWidgets('Control Center / the notification shade (inactive only) '
          'leave the video alone', (tester) async {
        await open(tester, MediaMode.video);
        await playVideoAt(tester, const Duration(minutes: 2));

        await lifecycle(tester, [AppLifecycleState.inactive]);

        expect(audio.calls, isEmpty);
        expect(audio.stopCalls, 1, reason: 'only the video-mode open');
      });

      testWidgets('a paused video stays paused', (tester) async {
        await open(tester, MediaMode.video);
        await playVideoAt(tester, const Duration(minutes: 2));
        values.add(YoutubePlayerValue(playerState: PlayerState.paused));
        await tester.pump();

        await lifecycle(tester, [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
        ]);

        expect(audio.calls, isEmpty);
      });

      testWidgets('a message with no audio version says why it paused, on '
          'return', (tester) async {
        final videoOnly = _sermon(9, audio: false, videoId: 'v9');
        await open(tester, MediaMode.video, sermon: videoOnly);
        await playVideoAt(tester, const Duration(minutes: 2));

        await lifecycle(tester, [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
        ]);
        expect(audio.calls, isEmpty);
        const note =
            'Video pauses in the background; this message has no audio '
            'version.';
        expect(find.text(note), findsNothing);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text(note), findsOneWidget);
      });
    });
  });

  group('video errors', () {
    final both = _sermon(5, videoId: 'vid5');
    late StreamController<YoutubePlayerValue> values;

    setUp(() {
      values = StreamController<YoutubePlayerValue>.broadcast();
      MediaPlayerScreen.debugDisableVideoEngine = true;
      MediaPlayerScreen.debugVideoValues = values.stream;
    });

    tearDown(() async {
      MediaPlayerScreen.debugDisableVideoEngine = false;
      MediaPlayerScreen.debugVideoValues = null;
      await values.close();
    });

    Future<void> open(WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides(),
          child: MaterialApp(
            theme: KharisTheme.light(),
            home: MediaPlayerScreen(sermon: both, mode: MediaMode.video),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('an embed error offers Listen instead and Try again; '
        'nothing leaves the app', (tester) async {
      final launched = <Object?>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      messenger.setMockMethodCallHandler(channel, (call) async {
        launched.add(call.arguments);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await open(tester);
      values.add(YoutubePlayerValue(error: YoutubeError.notEmbeddable));
      // One pump delivers the event, the next paints the banner.
      await tester.pump();
      await tester.pump();

      const banner = 'This video can\u2019t be played inside the app.';
      expect(find.text(banner), findsOneWidget);
      expect(find.text('Open in YouTube'), findsNothing);

      // Try again restarts the video in the app.
      await tester.ensureVisible(find.text('Try again'));
      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(find.text(banner), findsNothing);
      expect(launched, isEmpty, reason: 'nothing opens YouTube');

      values.add(YoutubePlayerValue(error: YoutubeError.notEmbeddable));
      await tester.pump();
      await tester.pump();
      await tester.ensureVisible(find.text('Listen instead'));
      await tester.tap(find.text('Listen instead'));
      await tester.pumpAndSettle();

      expect(audio.calls.single.sermon.id, both.id);
      expect(launched, isEmpty);
    });

    testWidgets('a video stuck unstarted for 15 s gets the banner', (
      tester,
    ) async {
      await open(tester);
      values.add(YoutubePlayerValue(playerState: PlayerState.unStarted));
      await tester.pump(const Duration(seconds: 14));
      expect(
        find.text('This video is taking too long to start.'),
        findsNothing,
      );

      await tester.pump(const Duration(seconds: 2));
      expect(
        find.text('This video is taking too long to start.'),
        findsOneWidget,
      );
    });

    testWidgets('a video that starts never trips the watchdog', (tester) async {
      await open(tester);
      values.add(YoutubePlayerValue(playerState: PlayerState.playing));
      await tester.pump(const Duration(seconds: 20));
      expect(
        find.text('This video is taking too long to start.'),
        findsNothing,
      );
    });

    testWidgets('a video that sits buffering without ever playing gets the '
        'banner (YouTube never delivered it)', (tester) async {
      await open(tester);
      values.add(YoutubePlayerValue(playerState: PlayerState.buffering));
      await tester.pump(const Duration(seconds: 16));
      expect(
        find.text('This video is taking too long to start.'),
        findsOneWidget,
      );
      expect(find.text('Listen instead'), findsOneWidget);
    });

    testWidgets('a playing video that stalls for 20 s says it stopped '
        'loading; playback resuming clears it', (tester) async {
      await open(tester);
      values.add(YoutubePlayerValue(playerState: PlayerState.playing));
      await tester.pump(const Duration(seconds: 5));
      values.add(YoutubePlayerValue(playerState: PlayerState.buffering));
      await tester.pump(const Duration(seconds: 19));
      expect(find.text('This video stopped loading.'), findsNothing);

      await tester.pump(const Duration(seconds: 2));
      expect(find.text('This video stopped loading.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);

      values.add(YoutubePlayerValue(playerState: PlayerState.playing));
      await tester.pump();
      await tester.pump();
      expect(find.text('This video stopped loading.'), findsNothing);
    });

    testWidgets('a short rebuffer while playing raises nothing', (
      tester,
    ) async {
      await open(tester);
      values.add(YoutubePlayerValue(playerState: PlayerState.playing));
      await tester.pump(const Duration(seconds: 5));
      values.add(YoutubePlayerValue(playerState: PlayerState.buffering));
      await tester.pump(const Duration(seconds: 3));
      values.add(YoutubePlayerValue(playerState: PlayerState.playing));
      await tester.pump(const Duration(seconds: 30));
      expect(find.text('This video stopped loading.'), findsNothing);
      expect(
        find.text('This video is taking too long to start.'),
        findsNothing,
      );
    });
  });

  // ── Share ───────────────────────────────────────────────────────────────────

  // Shared links lead into the Kharis app (full contract: app_links_test).
  group('share links', () {
    const origin = 'https://kharis-app-47c49.web.app';

    test('audio-only API message links its own id', () {
      final s = _sermon(2611, source: 'kharis-api');
      expect(sermonShareLink(s).toString(), '$origin/m/s2611');
    });

    test('watching links the canonical id at the current second', () {
      final s = _sermon(1, videoId: 'abc123', source: 'kharis-api');
      expect(
        sermonShareLink(
          s,
          asVideo: true,
          position: const Duration(seconds: 95),
        ).toString(),
        '$origin/m/yt_abc123?t=95&v=1',
      );
      expect(
        sermonShareLink(s).toString(),
        '$origin/m/yt_abc123',
        reason: 'listening shares the same message link',
      );
    });

    test('video-only feed message: Kharis link; text has no em dash', () {
      final s = _sermon(3, audio: false, videoId: 'xyz789', source: 'youtube');
      expect(sermonShareLink(s).toString(), '$origin/m/yt_xyz789');
      final text = sermonShareText(s);
      expect(
        text,
        'Message 3\nPastor A\nOpen in the Kharis app: $origin/m/yt_xyz789',
      );
      expect(text.contains('\u2014'), isFalse);
    });
  });

  // ── Playlists ───────────────────────────────────────────────────────────────

  group('playlists', () {
    final playlist = Playlist(
      id: 'p1',
      name: 'Sunday drive',
      sermonIds: const ['s3', 's1', 's2'],
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    setUp(() => MediaPlayerScreen.debugDisableVideoEngine = true);
    tearDown(() => MediaPlayerScreen.debugDisableVideoEngine = false);

    testWidgets('Play all plays the playlist as the queue, in its order', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...overrides(library: _library, playlists: [playlist]),
            playlistResolutionProvider.overrideWith(
              (ref, id) => PlaylistResolution(
                sermons: [_library[2], _library[0], _library[1]],
              ),
            ),
          ],
          child: MaterialApp(
            theme: KharisTheme.light(),
            home: const PlaylistDetailScreen(playlistId: 'p1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Play'));
      await tester.pumpAndSettle();

      final call = audio.calls.single;
      expect(call.sermon.id, 's3');
      expect(call.queue?.map((s) => s.id), ['s3', 's1', 's2']);
      expect(audio.queue?.next?.id, 's1', reason: 'Next continues the list');
    });

    test('the heart files messages into one Favorites doc', () async {
      final db = FakeFirebaseFirestore();
      final repo = PlaylistRepository(db, uid: 'm1');
      final doc = db
          .collection('users')
          .doc('m1')
          .collection('playlists')
          .doc(PlaylistRepository.favoritesId);

      repo.setLiked('s1', liked: true, favoritesExist: false);
      await pumpEventQueue();
      expect((await doc.get()).data()?['name'], 'Favorites');
      expect((await doc.get()).data()?['sermonIds'], ['s1']);

      repo.setLiked('s2', liked: true, favoritesExist: true);
      await pumpEventQueue();
      expect((await doc.get()).data()?['sermonIds'], ['s1', 's2']);

      repo.setLiked('s1', liked: false, favoritesExist: true);
      await pumpEventQueue();
      expect((await doc.get()).data()?['sermonIds'], ['s2']);
    });

    test(
      'a first like on a lagging snapshot adds to the stored list instead of '
      'replacing it; unlike clears every id the message was liked under',
      () async {
        final db = FakeFirebaseFirestore();
        final repo = PlaylistRepository(db, uid: 'm1');
        final doc = db
            .collection('users')
            .doc('m1')
            .collection('playlists')
            .doc(PlaylistRepository.favoritesId);
        final now = Timestamp.now();
        await doc.set({
          'name': 'Favorites',
          'sermonIds': ['s1', 's2'],
          'createdAt': now,
          'updatedAt': now,
        });

        repo.setLiked('yt_v3', liked: true, favoritesExist: false);
        await pumpEventQueue();
        expect((await doc.get()).data()?['sermonIds'], ['s1', 's2', 'yt_v3']);

        repo.setLiked(
          'yt_v1',
          liked: false,
          favoritesExist: true,
          aliases: ['s1'],
        );
        await pumpEventQueue();
        expect((await doc.get()).data()?['sermonIds'], ['s2', 'yt_v3']);
      },
    );

    testWidgets(
      'the heart waits for the Favorites snapshot, then likes the message '
      'under its canonical key',
      (tester) async {
        final db = FakeFirebaseFirestore();
        final repo = PlaylistRepository(db, uid: 'm1');
        final doc = db
            .collection('users')
            .doc('m1')
            .collection('playlists')
            .doc(PlaylistRepository.favoritesId);
        final liked = Playlist(
          id: PlaylistRepository.favoritesId,
          name: 'Favorites',
          sermonIds: const ['s1'],
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        );
        await tester.runAsync(
          () => doc.set({
            'name': liked.name,
            'sermonIds': liked.sermonIds,
            'createdAt': Timestamp.now(),
            'updatedAt': Timestamp.now(),
          }),
        );
        // Cold start: the stream has not delivered its first snapshot.
        final snapshots = StreamController<Playlist?>();
        addTearDown(snapshots.close);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              playlistRepositoryProvider.overrideWithValue(repo),
              favoritesProvider.overrideWith((ref) => snapshots.stream),
            ],
            child: MaterialApp(
              theme: KharisTheme.light(),
              home: Scaffold(
                body: LikeButton(sermon: _sermon(2, videoId: 'v2')),
              ),
            ),
          ),
        );

        await tester.tap(find.byType(LikeButton));
        await tester.pump();
        await tester.runAsync(pumpEventQueue);
        expect(
          find.text(
            'Your Favourites are still loading. Try again in a moment.',
          ),
          findsOneWidget,
        );
        final untouched = await tester.runAsync(doc.get);
        expect(untouched?.data()?['sermonIds'], ['s1']);

        snapshots.add(liked);
        await tester.pump();
        await tester.tap(find.byType(LikeButton));
        await tester.runAsync(pumpEventQueue);
        final after = await tester.runAsync(doc.get);
        expect(after?.data()?['sermonIds'], ['s1', 'yt_v2']);
      },
    );

    testWidgets('the heart stays filled across the audio <-> video swap', (
      tester,
    ) async {
      // Liked while watching the yt_ variant; the toggle swaps in the twin.
      final liked = Playlist(
        id: PlaylistRepository.favoritesId,
        name: 'Favorites',
        sermonIds: const ['yt_v2'],
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides(favorites: liked),
          child: MaterialApp(
            theme: KharisTheme.light(),
            home: Scaffold(
              body: LikeButton(sermon: _sermon(2, videoId: 'v2')),
            ),
          ),
        ),
      );
      await tester.pump();
      // Liked reads as "Remove from Favourites", the heart filled in.
      final heart = tester.widget<KIconButton>(find.byType(KIconButton));
      expect(heart.label, 'Remove from Favourites');
      expect(heart.icon, KIcons.heartFilled);
    });
  });

  // ── Notes ───────────────────────────────────────────────────────────────────

  group('note timestamps', () {
    testWidgets(
      'a timestamp plays its message from that moment, resolving it from '
      'recent snapshots before the archive loads',
      (tester) async {
        final target = _sermon(8);
        PlaybackHistory(cache).recordPlay(target);
        late WidgetRef captured;
        await tester.pumpWidget(
          ProviderScope(
            overrides: overrides(),
            child: MaterialApp(
              theme: KharisTheme.light(),
              home: Consumer(
                builder: (context, ref, _) {
                  captured = ref;
                  return const SizedBox();
                },
              ),
            ),
          ),
        );

        final result = await NoteAnchor.play(
          captured,
          's8',
          const Duration(minutes: 12, seconds: 34),
        );

        expect(result, NoteAnchorResult.started);
        expect(audio.calls.single.sermon.id, 's8');
        expect(
          audio.calls.single.startAt,
          const Duration(minutes: 12, seconds: 34),
        );
      },
    );
  });

  // ── Continue listening ──────────────────────────────────────────────────────

  group('Continue listening', () {
    test('one Recently played row per message across its variants', () {
      final api = _sermon(7, videoId: 'v7');
      const variant = Sermon(
        id: 'yt_v7',
        title: 'Message 7',
        speaker: 'Pastor A',
        audioUrl: '',
        videoId: 'v7',
        source: 'youtube',
      );
      final history = PlaybackHistory(cache)
        ..recordPlay(api)
        ..recordPlay(_sermon(1))
        ..recordPlay(variant);
      expect(cache.getRecentlyPlayed(), ['yt_v7', 's1']);
      expect(history.snapshots().map((s) => s.id), ['yt_v7', 's1']);

      history.recordPlay(api);
      expect(cache.getRecentlyPlayed(), ['s7', 's1']);
      expect(history.snapshots().map((s) => s.id), ['s7', 's1']);
    });

    test('the live stream is never recorded, saved or resumed', () {
      const live = Sermon(
        id: 'live',
        title: 'Live Stream',
        speaker: 'Kharis Church',
        audioUrl: '',
        videoId: 'liveA',
        source: 'youtube',
      );
      final history = PlaybackHistory(cache)
        ..recordPlay(live)
        ..savePosition(live, const Duration(minutes: 20));
      expect(cache.getRecentlyPlayed(), isEmpty);
      expect(history.snapshots(), isEmpty);
      expect(cache.positions, isEmpty);

      // A point left under the fixed id by an older build must not open the
      // next stream mid-way.
      cache.cachePlaybackPosition(
        'live',
        const Duration(minutes: 9).inMilliseconds,
      );
      expect(history.resumePoint(live.copyWith(videoId: 'liveB')), isNull);
      expect(history.lastUnfinished(), isNull);
    });

    test('picks the newest unfinished message, skipping finished ones', () {
      final history = PlaybackHistory(cache);
      final older = _sermon(1).copyWith(duration: const Duration(minutes: 40));
      final finished = _sermon(
        2,
      ).copyWith(duration: const Duration(minutes: 40));
      history
        ..recordPlay(older)
        ..savePosition(older, const Duration(minutes: 10))
        ..recordPlay(finished)
        ..savePosition(finished, const Duration(minutes: 39, seconds: 50));

      final unfinished = history.lastUnfinished();
      expect(unfinished?.sermon.id, 's1');
      expect(unfinished?.progress, 0.25);
    });
  });
}
