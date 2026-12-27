import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kharis_app/features/calendar/data/event_repository.dart';
import 'package:kharis_app/features/calendar/data/rsvp_repository.dart';
import 'package:kharis_app/features/home/data/inbox_repository.dart';
import 'package:kharis_app/features/home/data/news_repository.dart';
import 'package:kharis_app/features/home/presentation/screens/notifications_screen.dart';
import 'package:kharis_app/shared/providers/branch_provider.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/shared/providers/onboarding_provider.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/theme/kharis_theme.dart';

import 'support/fake_cache_service.dart';

/// The inbox loaded before the push arrived: the first load lacks the
/// tapped notification, the reload has it.
class _StaleThenFreshInbox extends InboxNotifier {
  static int builds = 0;

  @override
  Future<List<InboxItem>> build() async {
    builds++;
    if (builds == 1) return const [];
    return [
      InboxItem.fromApi({
        'id': 'n-9',
        'title': 'Service moved',
        'body': 'We meet at 11 this Sunday.',
        'is_read': false,
        'created_at': '2026-12-20T09:30:00.000Z',
      })!,
    ];
  }

  @override
  Future<void> markRead(String id) async {}
}

void main() {
  testWidgets('a tapped push missing from a stale inbox reloads it and opens', (
    tester,
  ) async {
    _StaleThenFreshInbox.builds = 0;
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const NotificationsScreen(inboxId: 'n-9'),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          cacheServiceProvider.overrideWithValue(FakeCacheService()),
          currentBranchProvider.overrideWith((ref) => Stream.value('London')),
          newsProvider.overrideWith((ref, branch) async => const <NewsItem>[]),
          upcomingEventsProvider.overrideWith(
            (ref, branch) => Stream.value(const <Event>[]),
          ),
          myRsvpsProvider.overrideWith((ref) => Stream.value(const <Rsvp>[])),
          inboxProvider.overrideWith(_StaleThenFreshInbox.new),
        ],
        child: MaterialApp.router(
          theme: KharisTheme.light(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(_StaleThenFreshInbox.builds, 2);
    expect(find.byKey(const ValueKey('inbox-detail')), findsOneWidget);
    expect(find.text('We meet at 11 this Sunday.'), findsWidgets);
  });
}
