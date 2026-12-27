import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kharis_app/features/onboarding/data/starter_messages.dart';
import 'package:kharis_app/features/onboarding/presentation/screens/first_message_screen.dart';
import 'package:kharis_app/features/onboarding/presentation/widgets/setup_frame.dart';
import 'package:kharis_app/features/player/data/first_hints.dart';
import 'package:kharis_app/features/player/presentation/widgets/mini_player.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/shared/providers/onboarding_provider.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import 'support/design_harness.dart';
import 'support/fake_audio_player_service.dart';
import 'support/fake_cache_service.dart';
import 'support/fake_sermon_repository.dart';

Sermon _s(
  String id, {
  int minutes = 20,
  String theme = 'Faith & Growth',
  DateTime? at,
  String? title,
  List<String> tags = const ['Kharis Church'],
}) => Sermon(
  id: id,
  title: title ?? 'Message $id',
  speaker: 'David Antwi',
  audioUrl: 'https://cdn.example/$id.mp3',
  category: theme,
  duration: Duration(minutes: minutes),
  publishedAt: at ?? DateTime(2026, 1, 1),
  tags: tags,
);

void main() {
  setUpAll(loadDesignAssets);
  final now = DateTime(2026, 12, 24);

  group('starterMessages', () {
    test('takes the picks, and skips one that is half an hour or more', () {
      final starters = starterMessages([
        _s('89394', minutes: 26),
        _s('73165', minutes: 30),
        _s('51876', minutes: 19),
        _s('67177', minutes: 11),
      ]);
      expect(
        {for (final x in starters) x.need: x.sermon.id},
        {
          StarterNeed.peace: '89394',
          StarterNeed.newToFaith: '51876',
          StarterNeed.prayer: '67177',
        },
      );
    });

    test('without them, the newest short message on the theme that starts '
        'something', () {
      final starters = starterMessages([
        _s('a', theme: 'Prayer & Fasting', at: DateTime(2024)),
        _s('b', theme: 'Prayer & Fasting', at: DateTime(2025)),
        _s(
          'c',
          theme: 'Prayer & Fasting',
          at: DateTime(2026),
          title: 'Why Should You Pray Part 3',
        ),
        _s('d', theme: 'Prayer & Fasting', minutes: 50, at: DateTime(2026)),
      ]);
      expect(starters.single.need, StarterNeed.prayer);
      expect(starters.single.sermon.id, 'b');
    });
  });

  group('mostRecentMessage', () {
    final library = [
      _s('kc', at: DateTime(2026, 12, 13)),
      _s('kp2', at: DateTime(2026, 12, 20), tags: ['KharisPhase2']),
    ];

    test('Kharis leaves Phase Two out, and Phase Two needs its tag', () {
      expect(mostRecentMessage(library, now: now)?.id, 'kc');
      expect(mostRecentMessage(library, now: now, phaseTwo: true)?.id, 'kp2');
      expect(
        mostRecentMessage([library.first], now: now, phaseTwo: true),
        isNull,
      );
    });

    test('an old Phase Two message is not offered as recent', () {
      final old = _s('x', at: DateTime(2025, 5, 25), tags: ['Kharis Phase 2']);
      expect(mostRecentMessage([old], now: now, phaseTwo: true), isNull);
    });
  });

  group('The first screen', () {
    late FakeAudioPlayerService audio;
    late SharedPreferences prefs;

    setUp(() async {
      audio = FakeAudioPlayerService();
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
    });

    final library = [
      _s('89394', minutes: 26, title: 'Relax, Do not be afraid!'),
      _s('67177', minutes: 11, title: 'Why Should You Pray'),
      _s(
        'new',
        minutes: 46,
        title: 'Getting Christmas Right',
        at: DateTime(2026, 12, 13),
      ),
    ];

    Future<GoRouter> pump(
      WidgetTester tester, {
      List<Sermon>? sermons,
      FakePagedSermonRepository? repo,
      double scale = 1,
      Size size = const Size(390, 844),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        initialLocation: '/first-message',
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Text('welcome')),
          GoRoute(
            path: '/first-message',
            builder: (_, _) => const FirstMessageScreen(),
          ),
          GoRoute(
            path: '/role-selection',
            builder: (_, _) =>
                const SetupFrame(child: Scaffold(body: Text('role'))),
          ),
          GoRoute(path: '/login', builder: (_, _) => const Text('login')),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sermonRepositoryProvider.overrideWithValue(
              repo ?? FakePagedSermonRepository([sermons ?? library]),
            ),
            sermonArchiveAutoHydrateProvider.overrideWithValue(false),
            cmsSermonsProvider.overrideWith((ref) => Stream.value(const [])),
            videosProvider.overrideWith((ref) async => const []),
            cacheServiceProvider.overrideWithValue(FakeCacheService()),
            audioPlayerServiceProvider.overrideWithValue(audio),
            sharedPreferencesProvider.overrideWithValue(prefs),
          ],
          child: MaterialApp.router(
            theme: KharisTheme.light(),
            routerConfig: router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('one tap plays, and it carries on into setup', (tester) async {
      await pump(tester);
      expect(find.text('Relax, Do not be afraid! · 26 min'), findsOneWidget);
      expect(find.text('Getting Christmas Right · 46 min'), findsOneWidget);
      expect(find.byKey(const ValueKey('first-latest-1')), findsNothing);
      expect(audio.playCalls, isEmpty, reason: 'nothing plays until a tap');

      await tester.tap(find.text('Peace in a hard season'));
      await tester.pumpAndSettle();
      expect(audio.playCalls.single.id, '89394');
      expect(find.byKey(const ValueKey('player-play-pause')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('first-continue')));
      await tester.tap(find.byKey(const Key('first-continue')));
      await tester.pumpAndSettle();
      expect(find.text('role'), findsOneWidget);
      expect(find.byType(MiniPlayer), findsOneWidget);
      expect(audio.stopCalls, 0);
    });

    testWidgets('back returns to the choices, then to Welcome', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Help with prayer'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('What do you need today?'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('welcome'), findsOneWidget);
    });

    testWidgets('Skip goes to setup with nothing playing', (tester) async {
      await pump(tester);
      await tester.ensureVisible(find.byKey(const Key('first-skip')));
      await tester.tap(find.byKey(const Key('first-skip')));
      await tester.pumpAndSettle();
      expect(find.text('role'), findsOneWidget);
      expect(find.byType(MiniPlayer), findsNothing);
    });

    testWidgets('offline with no library, it steps aside', (tester) async {
      await pump(
        tester,
        repo: FakePagedSermonRepository([const []], failFirstLoad: true),
      );
      expect(find.text('role'), findsOneWidget);
    });

    testWidgets('both steps lay out at 200% text on a small phone', (
      tester,
    ) async {
      await pump(tester, scale: 2, size: const Size(360, 640));
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Peace in a hard season'));
      await tester.tap(find.text('Peace in a hard season'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    test('someone who already has a message is not asked for one', () async {
      final asked = Provider<bool>(hasFirstMessage);
      ProviderContainer container() => ProviderContainer(
        overrides: [
          audioPlayerServiceProvider.overrideWithValue(audio),
          cacheServiceProvider.overrideWithValue(FakeCacheService()),
        ],
      );
      final before = container();
      expect(before.read(asked), isFalse);
      before.dispose();
      await audio.play(library.first);
      final after = container();
      expect(after.read(asked), isTrue);
      after.dispose();
    });
  });

  group('FirstHints', () {
    late SharedPreferences prefs;
    var today = DateTime(2026, 12, 24);
    FirstHints hints() => FirstHints(prefs, () => today);

    setUp(() async {
      today = DateTime(2026, 12, 24);
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
    });

    test('never for people who were here before', () {
      expect(hints().take(FirstHint.placeSaved), isFalse);
    });

    test('each once, one a day, none for what they have found', () {
      hints().begin();
      expect(hints().take(FirstHint.placeSaved), isTrue);
      expect(hints().take(FirstHint.transcript), isFalse, reason: 'same day');
      today = DateTime(2026, 12, 25);
      expect(hints().take(FirstHint.placeSaved), isFalse, reason: 'seen');
      hints().found(FirstHint.transcript);
      expect(hints().take(FirstHint.transcript), isFalse, reason: 'found');
      expect(hints().take(FirstHint.keepIt), isTrue);
    });

    test('the place hint waits for a pause well into a message', () async {
      final audio = FakeAudioPlayerService();
      final c = ProviderContainer(
        overrides: [
          audioPlayerServiceProvider.overrideWithValue(audio),
          firstHintsProvider.overrideWith((ref) => _Recorder()),
        ],
      );
      addTearDown(c.dispose);
      c.listen(firstHintMomentsProvider, (_, _) {});
      final seen = (c.read(firstHintsProvider) as _Recorder).offered;
      Future<void> state(bool playing, ProcessingState s) async {
        audio.playerStates.add(PlayerState(playing, s));
        await Future<void>.delayed(Duration.zero);
      }

      await state(true, ProcessingState.ready);
      audio.positionValue = const Duration(minutes: 1);
      await state(false, ProcessingState.ready);
      expect(seen, isEmpty);

      await state(true, ProcessingState.ready);
      audio.positionValue = const Duration(minutes: 6);
      await state(false, ProcessingState.ready);
      expect(seen, [FirstHint.placeSaved]);

      await state(true, ProcessingState.ready);
      await state(true, ProcessingState.completed);
      expect(seen, [FirstHint.placeSaved, FirstHint.keepIt]);
    });
  });
}

class _Recorder extends FirstHints {
  _Recorder() : super(null, DateTime.now);

  final offered = <FirstHint>[];

  @override
  void offer(FirstHint hint) => offered.add(hint);
}
