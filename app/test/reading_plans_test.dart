import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/features/home/data/bible_repository.dart';
import 'package:kharis_app/features/plans/data/plan_progress_repository.dart';
import 'package:kharis_app/features/plans/data/reading_plans.dart';
import 'package:kharis_app/features/plans/presentation/plan_routes.dart';
import 'package:kharis_app/features/plans/providers/plan_providers.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/theme/kharis_theme.dart';

import 'support/fake_cache_service.dart';

ReadingPlan _plan(String id) => readingPlanById(id)!;

Future<FakeCacheService> _pumpPlans(
  WidgetTester tester, {
  String initial = kPlansPath,
  FakeCacheService? cache,
}) async {
  final store = cache ?? FakeCacheService();
  final router = GoRouter(
    initialLocation: initial,
    routes: [
      GoRoute(
        path: '/bible',
        builder: (_, _) => const Scaffold(body: Text('bible')),
        routes: [
          plansRoute,
          GoRoute(
            path: ':book/:chapter',
            builder: (_, state) => Scaffold(
              body: Text(
                'reader ${state.pathParameters['book']} '
                '${state.pathParameters['chapter']}',
              ),
            ),
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [cacheServiceProvider.overrideWithValue(store)],
      child: MaterialApp.router(
        theme: KharisTheme.light(),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('catalog', () {
    test('every plan has a unique id and covers its chapters in order', () {
      expect(
        {for (final p in kReadingPlans) p.id}.length,
        kReadingPlans.length,
      );
      final nt = _plan('nt-90');
      expect(nt.length, 90);
      final chapters = nt.days.expand((d) => d).toList();
      expect(chapters.length, 260);
      expect(chapters.first.usfm, 'MAT');
      expect(chapters.last.usfm, 'REV');
      expect(nt.days.every((d) => d.isNotEmpty), isTrue);
    });

    test('a one-chapter-a-day plan reads one chapter each day', () {
      final john = _plan('john-21');
      expect(john.length, 21);
      expect(john.dayLabel(0), 'John 1');
      expect(john.dayLabel(20), 'John 21');
    });

    test('readings are named run by run', () {
      expect(
        readingLabel(const [
          BibleLocation('LUK', 9),
          BibleLocation('LUK', 10),
          BibleLocation('LUK', 11),
        ]),
        'Luke 9–11',
      );
      expect(
        readingLabel(const [
          BibleLocation('MAT', 28),
          BibleLocation('MRK', 1),
          BibleLocation('MRK', 2),
        ]),
        'Matthew 28 · Mark 1–2',
      );
    });
  });

  group('progress', () {
    test('start, mark days, leave; kept across instances', () {
      final cache = FakeCacheService();
      final repo = PlanProgressRepository(cache);

      repo.start('john-21');
      repo.setDayRead('john-21', 0, read: true);
      repo.setDayRead('john-21', 1, read: true);
      expect(repo.all['john-21']!.nextDay(21), 2);

      final again = PlanProgressRepository(cache);
      expect(again.all['john-21']!.done, {0, 1});

      again.setDayRead('john-21', 0, read: false);
      expect(again.all['john-21']!.nextDay(21), 0);

      again.leave('john-21');
      expect(PlanProgressRepository(cache).all, isEmpty);
    });

    test('a finished plan is no longer active', () {
      final container = ProviderContainer(
        overrides: [cacheServiceProvider.overrideWithValue(FakeCacheService())],
      );
      addTearDown(container.dispose);
      final repo = container.read(planProgressRepositoryProvider);

      repo.start('esther-10');
      expect(container.read(activePlansProvider).single.plan.id, 'esther-10');

      for (var d = 0; d < 10; d++) {
        repo.setDayRead('esther-10', d, read: true);
      }
      expect(container.read(activePlansProvider), isEmpty);
    });
  });

  group('screens', () {
    testWidgets('joining a challenge starts it and opens its days', (
      tester,
    ) async {
      final cache = await _pumpPlans(tester);

      await _tap(tester, find.byKey(const Key('plans-join-nt-90')));
      expect(find.text('Day 1 of 90'), findsOneWidget);
      expect(PlanProgressRepository(cache).all.keys, contains('nt-90'));
    });

    testWidgets('marking a day moves the plan on; a day opens the reader', (
      tester,
    ) async {
      await _pumpPlans(tester, initial: planDetailPath('john-21'));

      await _tap(tester, find.byKey(const Key('plan-start')));
      expect(find.text('Day 1 of 21'), findsOneWidget);

      await _tap(tester, find.byKey(const Key('plan-mark-next')));
      expect(find.text('Day 2 of 21'), findsOneWidget);
      expect(find.text('Read John 2'), findsOneWidget);

      await _tap(tester, find.byKey(const Key('plan-read-next')));
      expect(find.text('reader JHN 2'), findsOneWidget);
    });

    testWidgets('a started plan shows under Continue your plans', (
      tester,
    ) async {
      final cache = FakeCacheService();
      PlanProgressRepository(cache).start('romans-16');
      await _pumpPlans(tester, cache: cache);

      expect(find.byKey(const Key('plans-active-romans-16')), findsOneWidget);
      expect(find.byKey(const Key('plans-browse-romans-16')), findsNothing);
    });
  });
}
