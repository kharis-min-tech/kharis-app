import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:just_audio/just_audio.dart' show PlayerState, ProcessingState;

import 'package:kharis_app/theme/kharis_theme.dart';
import 'package:kharis_app/features/notes/data/note_repository.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_controls.dart';
import 'package:kharis_app/features/player/data/related_messages.dart';
import 'package:kharis_app/features/player/presentation/screens/media_player_screen.dart';
import 'package:kharis_app/features/playlists/data/playlist_repository.dart';
import 'package:kharis_app/features/playlists/providers/playlist_providers.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/shared/providers/notes_provider.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';

import 'support/fake_audio_player_service.dart';
import 'support/fake_cache_service.dart';

Sermon _s(
  String id, {
  String speaker = 'David Antwi',
  String? series,
  DateTime? at,
  String? videoId,
  bool audio = true,
  Duration? duration,
  List<String> related = const [],
  String? artworkUrl,
}) => Sermon(
  id: id,
  title: 'Message $id',
  speaker: speaker,
  audioUrl: audio ? 'https://cdn.example/$id.mp3' : '',
  series: series,
  publishedAt: at,
  videoId: videoId,
  duration: duration,
  relatedIds: related,
  artworkUrl: artworkUrl,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ── Model ───────────────────────────────────────────────────────────────────

  group('Sermon related ids and tags', () {
    test('survive the archive round trip and copyWith', () {
      final s = _s('1', related: ['2', '3']).copyWith(tags: ['PDAK', 'Kharis']);
      final back = Sermon.fromJson(s.toJson());
      expect(back, s);
      expect(back.relatedIds, ['2', '3']);
      expect(back.tags, ['PDAK', 'Kharis']);
      expect(back.copyWith(title: 'x').relatedIds, ['2', '3']);
    });

    test('caches written before them still load; empty lists are omitted', () {
      final legacy = {'id': '1', 'title': 'T', 'speaker': 'S', 'audioUrl': ''};
      final s = Sermon.fromJson(legacy);
      expect(s.relatedIds, isEmpty);
      expect(s.tags, isEmpty);
      expect(s.toJson().keys, isNot(contains('relatedIds')));
      expect(s.toJson().keys, isNot(contains('tags')));
    });
  });

  // ── Ranking ─────────────────────────────────────────────────────────────────

  group('relatedMessages', () {
    Sermon themed(
      String id,
      String title, {
      DateTime? at,
      String? theme,
      List<String> passages = const [],
      String? series,
      String? videoId,
      List<String> related = const [],
    }) => _s(
      id,
      series: series,
      at: at,
      videoId: videoId,
      related: related,
    ).copyWith(title: title, category: theme, passages: passages);

    final current = themed(
      '100',
      'Walking By Faith',
      theme: 'Faith & Growth',
      series: 'Faith Walk',
      at: DateTime(2024, 5, 10),
      videoId: 'v100',
      related: ['300', '999', '100', 'part'],
      passages: ['Hebrews 11:1-6'],
    );
    // The CMS copy of the same message, carrying one more site pick.
    final currentVariant = _s(
      'yt_v100',
      audio: false,
      videoId: 'v100',
      related: ['400'],
    );
    final library = [
      themed(
        'theme-far',
        'Standing Firm',
        theme: 'Faith & Growth',
        at: DateTime(2020),
      ),
      themed(
        'theme-near',
        'Growing Up',
        theme: 'Faith & Growth',
        at: DateTime(2024, 6),
      ),
      themed(
        'theme-title',
        'The Faith That Speaks',
        theme: 'Faith & Growth',
        at: DateTime(2015),
      ),
      themed(
        'chapter',
        'The Substance',
        theme: 'Prayer & Fasting',
        passages: ['Hebrews 11:32'],
      ),
      themed(
        'other-chapter',
        'Entering Rest',
        theme: 'Prayer & Fasting',
        passages: ['Hebrews 1:1'],
      ),
      // By the same speaker and new, but about something else.
      themed('newest', 'Raising Teens', theme: 'Parenting & Children'),
      themed(
        'part',
        'Walking By Faith Part 2',
        theme: 'Faith & Growth',
        series: 'Faith Walk',
      ),
      _s('short', videoId: 'vs', duration: const Duration(minutes: 1)),
      _s('400', speaker: 'Other'),
      _s('yt_v300', audio: false, videoId: 'v300'),
      _s('300', speaker: 'Other', videoId: 'v300'),
      currentVariant,
      current,
    ];
    List<String> ids(Iterable<Sermon> sermons) => [
      for (final s in sermons) s.id,
    ];

    test('the same Bible chapter, then the same theme: closest title, then '
        'closest in time; a site pick about something else is left out', () {
      expect(ids(relatedMessages(current, library, limit: 20)), [
        'chapter',
        'theme-title',
        'theme-near',
        'theme-far',
      ]);
    });

    test('never padded with the speaker\'s newest, and the rest of the '
        'series is left to its own block', () {
      final all = ids(relatedMessages(current, library, limit: 20));
      expect(all, isNot(contains('newest')));
      expect(all, isNot(contains('other-chapter')));
      expect(all, isNot(contains('part')));
    });

    test('the site\'s picks only settle a tie on theme', () {
      final picked = current.copyWith(relatedIds: ['theme-far']);
      expect(ids(relatedMessages(picked, [...library]..remove(current))), [
        'chapter',
        'theme-title',
        'theme-far',
      ]);
    });

    test('one per series, opening on theme at its first unfinished part', () {
      Sermon part(int n) => themed(
        'p$n',
        'Growing Part $n',
        theme: 'Faith & Growth',
        series: 'Growing',
        at: DateTime(2024, 5, 10 + n),
      );
      final all = [current, part(3), part(2), part(1)];
      expect(ids(relatedMessages(current, all)), ['p1']);
      expect(ids(relatedMessages(current, all, skip: (s) => s.id == 'p1')), [
        'p2',
      ]);
    });

    test('at most three, and what is skipped makes room for the next', () {
      expect(ids(relatedMessages(current, library)), hasLength(3));
      expect(
        ids(
          relatedMessages(
            current,
            library,
            limit: 2,
            skip: (s) => s.id == 'chapter',
          ),
        ),
        ['theme-title', 'theme-near'],
      );
    });

    test('nothing related: empty, never the message itself', () {
      expect(relatedMessages(current, [current, currentVariant]), isEmpty);
      final odd = themed('x', 'Untitled', theme: 'Other');
      expect(
        relatedMessages(odd, [odd, themed('y', 'Untitled', theme: 'Other')]),
        isEmpty,
        reason: 'the catch-all theme relates nothing',
      );
    });
  });

  group('a series', () {
    final day = DateTime(2026, 11);
    final parts = [
      // The library is newest first; parts 2 and 3 share a day.
      _s('4', series: 'Portraits', at: DateTime(2026, 11, 22)),
      _s(
        '2',
        series: 'Portraits',
        at: DateTime(2026, 11, 8),
      ).copyWith(title: 'Portraits: Part 2'),
      _s(
        '3',
        series: ' portraits',
        at: DateTime(2026, 11, 8),
      ).copyWith(title: 'Portraits: Part 3'),
      _s('1', series: 'Portraits', at: day),
      _s('else', at: DateTime(2026, 12)),
    ];

    test('runs in preaching order, whatever part it is opened from', () {
      for (final part in parts.take(4)) {
        expect(seriesOf(part, parts).map((s) => s.id), ['1', '2', '3', '4']);
      }
      expect(seriesOf(parts.last, parts), isEmpty);
    });

    test('the next part follows; the last has none', () {
      expect(nextInSeries(parts[1], parts)?.id, '3');
      expect(nextInSeries(parts[0], parts), isNull);
      expect(nextInSeries(parts.last, parts), isNull);
    });
  });

  // ── Player ──────────────────────────────────────────────────────────────────

  group('player', () {
    late FakeAudioPlayerService audio;

    setUp(() => audio = FakeAudioPlayerService());

    Future<void> open(
      WidgetTester tester,
      Sermon sermon, {
      List<Sermon> library = const [],
      List<Sermon>? queue,
      MediaMode mode = MediaMode.audio,
      Brightness brightness = Brightness.dark,
      bool reduceMotion = false,
      bool simple = false,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            audioPlayerServiceProvider.overrideWithValue(audio),
            cacheServiceProvider.overrideWithValue(FakeCacheService()),
            sermonsProvider.overrideWith((ref) async => library),
            playlistsProvider.overrideWith(
              (ref) => Stream.value(const <Playlist>[]),
            ),
            favoritesProvider.overrideWith((ref) => Stream.value(null)),
            notesProvider.overrideWith((ref) => Stream.value(const <Note>[])),
          ],
          child: MaterialApp(
            theme: brightness == Brightness.dark
                ? KharisTheme.dark()
                : KharisTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: reduceMotion),
              child: child!,
            ),
            home: MediaPlayerScreen(
              sermon: sermon,
              mode: mode,
              queue: queue,
              simple: simple,
            ),
          ),
        ),
      );
      await tester.pump();
    }

    /// About is in the ⋯ menu, not on the page.
    Future<void> openAbout(WidgetTester tester) async {
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('player-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('player-more-about')));
      await tester.pumpAndSettle();
    }

    group('under the player', () {
      final current = _s(
        '1',
        series: 'Grace',
      ).copyWith(category: 'Faith & Growth');
      final library = [
        _s('2', series: 'Grace', at: DateTime(2026, 2)),
        current.copyWith(publishedAt: DateTime(2026)),
        _s(
          '9',
          at: DateTime(2021, 5),
          duration: const Duration(minutes: 41),
        ).copyWith(category: 'Faith & Growth'),
      ];

      testWidgets('the next part of the series, then what is related, by date '
          'and length', (tester) async {
        await audio.play(current, queue: [current]);
        await open(tester, library[1], library: library, queue: [current]);

        final rail = find.byKey(const Key('player-related'));
        expect(
          find.descendant(of: rail, matching: find.text('Message 9')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: rail, matching: find.text('1 May 2021 · 41 min')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: rail, matching: find.text('Message 2')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: rail,
            matching: find.textContaining('Next in this series'),
          ),
          findsOneWidget,
        );
        expect(find.text('Up next'), findsNothing, reason: 'the queue has it');
      });

      testWidgets('a tap plays it and leaves the member\'s queue next', (
        tester,
      ) async {
        await audio.play(current, queue: [current]);
        await audio.addToQueue(_s('7'));
        await open(tester, current, library: library);

        final row = find.text('Message 9');
        await tester.ensureVisible(row);
        await tester.tap(row);
        await tester.pumpAndSettle();

        expect(audio.current?.id, '9');
        expect([for (final s in audio.queue!.items) s.id], ['9', '7']);
        expect([for (final s in audio.queue!.yours) s.id], ['7']);
      });

      testWidgets('the member\'s queue survives a switch to Watch and back', (
        tester,
      ) async {
        MediaPlayerScreen.debugDisableVideoEngine = true;
        addTearDown(() => MediaPlayerScreen.debugDisableVideoEngine = false);
        final both = _s('1', videoId: 'v1');
        await audio.play(both, queue: [both, _s('2')], title: 'Grace');
        await audio.addToQueue(_s('7'));
        await open(tester, both);

        await tester.tap(find.text('Watch'));
        await tester.pumpAndSettle();
        expect(audio.queue, isNull, reason: 'video owns playback');
        await tester.tap(find.text('Listen'));
        await tester.pumpAndSettle();

        expect([for (final s in audio.queue!.yours) s.id], ['7']);
        expect([for (final s in audio.queue!.rest) s.id], ['2']);
        expect(audio.queue!.title, 'Grace');
      });

      testWidgets('hidden when nothing is related', (tester) async {
        await audio.play(current, queue: [current]);
        await open(tester, current, library: [current], queue: [current]);

        expect(find.byKey(const Key('player-related')), findsNothing);
        expect(find.text('You might also like'), findsNothing);
      });
    });

    testWidgets('Explore leaves out the speaker of most of the library', (
      tester,
    ) async {
      final guest = _s('5', speaker: 'Guest Speaker');
      final library = [_s('1'), _s('2'), _s('3'), guest];

      await audio.play(library.first);
      await open(tester, library.first, library: library);
      expect(find.byKey(const Key('player-about')), findsNothing);
      await openAbout(tester);
      expect(find.byKey(const Key('player-about')), findsOneWidget);
      expect(find.byKey(const Key('player-explore-speaker')), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await audio.play(guest);
      await open(tester, guest, library: library);
      await openAbout(tester);
      expect(find.byKey(const Key('player-explore-speaker')), findsOneWidget);
    });

    group('Explore', () {
      testWidgets('a series tile closes the player and opens that '
          "series' page in Messages", (tester) async {
        final current = _s('1', series: 'Grace');
        await audio.play(current, queue: [current]);
        final router = GoRouter(
          initialLocation: '/home',
          routes: [
            GoRoute(path: '/home', builder: (_, _) => const Text('home')),
            GoRoute(
              path: '/messages',
              builder: (_, _) => const Text('messages page'),
              routes: [
                GoRoute(
                  path: 'collection',
                  builder: (_, state) =>
                      Text('collection ${state.uri.queryParameters}'),
                ),
              ],
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              audioPlayerServiceProvider.overrideWithValue(audio),
              cacheServiceProvider.overrideWithValue(FakeCacheService()),
              sermonsProvider.overrideWith((ref) async => [current]),
              playlistsProvider.overrideWith(
                (ref) => Stream.value(const <Playlist>[]),
              ),
              favoritesProvider.overrideWith((ref) => Stream.value(null)),
              notesProvider.overrideWith((ref) => Stream.value(const <Note>[])),
            ],
            child: MaterialApp.router(
              theme: KharisTheme.dark(),
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final container = ProviderScope.containerOf(
          tester.element(find.text('home')),
        );
        // An earlier Messages filter must not narrow the series' page.
        container.read(selectedSpeakerProvider.notifier).state = 'Someone';
        unawaited(
          Navigator.of(tester.element(find.text('home'))).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  MediaPlayerScreen(sermon: current, queue: [current]),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await openAbout(tester);
        final tile = find.byKey(const Key('player-explore-series'));
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        expect(find.text('More from Grace'), findsOneWidget);
        await tester.tap(tile);
        await tester.pumpAndSettle();

        expect(find.byType(MediaPlayerScreen), findsNothing);
        expect(find.text('collection {series: Grace}'), findsOneWidget);
        expect(
          router.routerDelegate.currentConfiguration.uri.toString(),
          '/messages/collection?series=Grace',
        );
      });

      // A message filed under a topic but no series: the label above the
      // artwork and the one under the title both open that topic's list.
      for (final where in ['header', 'line under the title']) {
        testWidgets('tapping "Purpose & Mission" in the $where closes the '
            "player and opens that theme's page in Messages", (tester) async {
          const current = Sermon(
            id: 'pm',
            title: 'Dealing With Adversaries Of Destiny',
            speaker: 'David Antwi',
            audioUrl: 'https://cdn.example/pm.mp3',
            category: 'Purpose & Mission',
          );
          await audio.play(current, queue: [current]);
          final router = GoRouter(
            initialLocation: '/home',
            routes: [
              GoRoute(path: '/home', builder: (_, _) => const Text('home')),
              GoRoute(
                path: '/messages',
                builder: (_, _) => const Text('messages page'),
                routes: [
                  GoRoute(
                    path: 'collection',
                    builder: (_, state) =>
                        Text('collection ${state.uri.queryParameters}'),
                  ),
                ],
              ),
            ],
          );
          addTearDown(router.dispose);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                audioPlayerServiceProvider.overrideWithValue(audio),
                cacheServiceProvider.overrideWithValue(FakeCacheService()),
                sermonsProvider.overrideWith((ref) async => [current]),
                playlistsProvider.overrideWith(
                  (ref) => Stream.value(const <Playlist>[]),
                ),
                favoritesProvider.overrideWith((ref) => Stream.value(null)),
                notesProvider.overrideWith(
                  (ref) => Stream.value(const <Note>[]),
                ),
              ],
              child: MaterialApp.router(
                theme: KharisTheme.dark(),
                routerConfig: router,
              ),
            ),
          );
          await tester.pumpAndSettle();
          final container = ProviderScope.containerOf(
            tester.element(find.text('home')),
          );
          container.read(selectedSpeakerProvider.notifier).state = 'Someone';
          unawaited(
            Navigator.of(tester.element(find.text('home'))).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    const MediaPlayerScreen(sermon: current, queue: [current]),
              ),
            ),
          );
          await tester.pumpAndSettle();

          if (where == 'header') {
            expect(find.text('PURPOSE & MISSION'), findsOneWidget);
            await tester.tap(find.byKey(const Key('player-header-collection')));
          } else {
            await tester.ensureVisible(
              find.text('Dealing With Adversaries Of Destiny').first,
            );
            await tester.pumpAndSettle();
            await tester.tapOnText(
              // The line under the title comes before the Explore tile.
              find.textRange.ofSubstring('Purpose & Mission').first,
            );
          }
          await tester.pumpAndSettle();

          expect(find.byType(MediaPlayerScreen), findsNothing);
          expect(sermonTopic(current), 'Purpose & Mission');
          expect(
            find.text('collection {topic: Purpose & Mission}'),
            findsOneWidget,
          );
        });
      }
    });

    testWidgets('during setup: the message and its controls, nothing else', (
      tester,
    ) async {
      final current = _s(
        '1',
        videoId: 'v1',
      ).copyWith(category: 'Faith & Growth', transcriptUrl: 'https://t/1');
      final library = [current, _s('9').copyWith(category: 'Faith & Growth')];
      await audio.play(current, queue: [current]);
      await open(tester, current, library: library, simple: true);
      await tester.pumpAndSettle();

      expect(find.byType(PlayerControls), findsOneWidget);
      expect(find.byKey(const Key('skip-back')), findsOneWidget);
      expect(find.byKey(const Key('skip-forward')), findsOneWidget);
      expect(find.text('You might also like'), findsNothing);
      for (final key in const [
        'player-more',
        'player-action-queue',
        'player-action-notes',
        'player-action-transcript',
        'player-action-share',
      ]) {
        expect(find.byKey(Key(key)), findsNothing, reason: key);
      }
      expect(find.text('Watch'), findsNothing);
    });

    testWidgets('Transcript shows on a message that came without its link', (
      tester,
    ) async {
      final stale = _s('1');
      final library = [stale.copyWith(transcriptUrl: 'https://t/1')];
      await audio.play(stale, queue: [stale]);
      await open(tester, stale, library: library);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('player-action-transcript')), findsOneWidget);
    });

    test('a saved message keeps its transcript link', () {
      final kept = Sermon.fromJson(
        _s('1').copyWith(transcriptUrl: 'https://t/1').toJson(),
      );
      expect(kept.transcriptUrl, 'https://t/1');
    });

    group('compact bar', () {
      // Enough under the player for the transport to scroll away.
      final current = _s('1').copyWith(category: 'Faith & Growth');
      final library = [
        current,
        for (final id in ['6', '7', '8', '9'])
          _s(id).copyWith(category: 'Faith & Growth'),
      ];

      bool barShown(WidgetTester tester) =>
          tester
              .widget<AnimatedOpacity>(
                find.ancestor(
                  of: find.byKey(const Key('player-compact-bar')),
                  matching: find.byType(AnimatedOpacity),
                ),
              )
              .opacity ==
          1;

      testWidgets('appears only once the transport has scrolled away, and '
          'pauses from there', (tester) async {
        // Split screen: on a whole phone the page hardly scrolls.
        tester.view
          ..physicalSize = const Size(360, 400)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await audio.play(current, queue: [current]);
        await open(tester, current, library: library, queue: [current]);
        await tester.pumpAndSettle();
        expect(barShown(tester), isFalse, reason: 'transport on screen');

        await tester.drag(
          find.byKey(const Key('player-scroll')),
          const Offset(0, -2000),
        );
        await tester.pumpAndSettle();
        expect(barShown(tester), isTrue, reason: 'transport scrolled away');

        // Playing: the bar offers Pause; paused: Play resumes.
        audio.playerStates.add(PlayerState(true, ProcessingState.ready));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('player-compact-play')));
        await tester.pump();
        expect(audio.pauseCalls, 1);
        audio.playerStates.add(PlayerState(false, ProcessingState.ready));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('player-compact-play')));
        await tester.pump();
        expect(audio.resumeCalls, 1);
      });
    });

    group('page colour', () {
      final art = _s('1', artworkUrl: 'https://cdn.example/1.jpg');

      for (final brightness in Brightness.values) {
        testWidgets('the player sits on the page colour, whatever the '
            'artwork ($brightness)', (tester) async {
          await audio.play(art);
          await open(tester, art, brightness: brightness);
          await tester.pumpAndSettle();

          final page = brightness == Brightness.dark
              ? KharisColors.dark
              : KharisColors.light;
          expect(
            tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
            page.bg,
          );
          final title = tester.widget<Text>(find.text('Message 1').first);
          expect(title.style!.color, page.text);
        });
      }
    });
  });
}
