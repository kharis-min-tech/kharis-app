import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kharis_app/core/services/notification_service.dart';
import 'package:kharis_app/features/onboarding/data/auth_repository.dart';
import 'package:kharis_app/features/settings/presentation/screens/edit_profile_screen.dart';
import 'package:kharis_app/shared/models/user.dart';
import 'package:kharis_app/shared/providers/admin_provider.dart';
import 'package:kharis_app/shared/providers/auth_provider.dart';
import 'package:kharis_app/shared/providers/notification_provider.dart';
import 'package:kharis_app/shared/providers/onboarding_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import 'support/fake_api_auth.dart';
import 'support/more_screen_overrides.dart';

class _QuietNotifications extends NotificationService {
  @override
  Future<void> switchBranchTopic({String? from, String? to}) async {}
}

final _member = User(
  id: 'member-1',
  email: 'grace@kharis.org',
  displayName: 'Grace',
  firstName: 'Grace',
  lastName: 'Oyelaran',
  role: 'member',
  phone: '+44 7700 900123',
  createdAt: DateTime(2024),
);

Finder _field(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(EditableText),
);

KButton _saveButton(WidgetTester tester) =>
    tester.widget<KButton>(find.byKey(const ValueKey('profile-save')));

/// Pumps Edit profile on top of a stub page, so a pop after saving shows
/// 'route:/'.
Future<FakeApiAuth> _pump(WidgetTester tester, {FakeApiAuth? api}) async {
  SharedPreferences.setMockInitialValues({'onboarding_branch': 'London'});
  final prefs = await SharedPreferences.getInstance();
  final fake = api ?? FakeApiAuth(_member);
  final router = GoRouter(
    initialLocation: '/edit',
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: Text('route:/')),
        routes: [
          GoRoute(path: 'edit', builder: (_, _) => const EditProfileScreen()),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        currentUserProvider.overrideWith((ref) => Stream.value(_member)),
        apiAuthRepositoryProvider.overrideWithValue(fake),
        branchesProvider.overrideWith((ref) => Stream.value(const [])),
        notificationServiceProvider.overrideWithValue(_QuietNotifications()),
        ...moreScreenOverrides(),
      ],
      child: MaterialApp.router(
        theme: KharisTheme.light(),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

Future<void> _save(WidgetTester tester) async {
  final save = find.byKey(const ValueKey('profile-save'));
  await tester.ensureVisible(save);
  await tester.pumpAndSettle();
  await tester.tap(save);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('fills the form from the profile and reloads it', (tester) async {
    final api = await _pump(tester);
    expect(api.refreshes, 1);
    expect(find.text('Grace'), findsNWidgets(2));
    expect(find.text('Oyelaran'), findsOneWidget);
    expect(find.text('+44 7700 900123'), findsOneWidget);
    // Nothing to save until something changes.
    expect(_saveButton(tester).onPressed, isNull);
  });

  testWidgets('saves only the fields that changed, then closes', (
    tester,
  ) async {
    final api = await _pump(tester);
    await tester.enterText(_field('profile-display-name'), 'Grace O ');
    await tester.enterText(_field('profile-phone'), '+44 7700 900999');
    await tester.pump();
    expect(_saveButton(tester).onPressed, isNotNull);

    await _save(tester);

    final update = api.updates.single;
    expect(update.displayName, 'Grace O');
    expect(update.phone, '+44 7700 900999');
    expect(update.firstName, isNull);
    expect(update.lastName, isNull);
    expect(update.photoUrl, isNull);
    expect(update.dob, isNull);
    expect(find.text('Profile updated'), findsOneWidget);
    expect(find.text('route:/'), findsOneWidget);
  });

  testWidgets('a cleared field is sent as empty', (tester) async {
    final api = await _pump(tester);
    await tester.enterText(_field('profile-last-name'), '');
    await tester.pump();
    await _save(tester);
    expect(api.updates.single.lastName, '');
    expect(find.text('Profile updated'), findsOneWidget);
  });

  testWidgets('says which fields the API did not keep', (tester) async {
    final api = FakeApiAuth(_member)..ignores = {'phone', 'photoUrl'};
    await _pump(tester, api: api);
    await tester.enterText(_field('profile-first-name'), 'Gracie');
    await tester.enterText(_field('profile-phone'), '+44 7700 900999');
    await tester.enterText(
      _field('profile-photo-url'),
      'https://example.org/me.jpg',
    );
    await tester.pump();
    await _save(tester);

    expect(
      find.text(
        'Profile updated, but your avatar and phone number could not be '
        'saved yet.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('an invalid avatar address is caught before saving', (
    tester,
  ) async {
    final api = await _pump(tester);
    await tester.enterText(_field('profile-photo-url'), 'not a url');
    await tester.pump();
    await _save(tester);

    expect(api.updates, isEmpty);
    expect(
      find.text('Enter a web address starting with https://'),
      findsOneWidget,
    );
    expect(find.text('route:/'), findsNothing);
  });

  testWidgets('a failed save says why and keeps the edits', (tester) async {
    final api = FakeApiAuth(_member)
      ..error = const AuthRequestException('No internet connection');
    await _pump(tester, api: api);
    await tester.enterText(_field('profile-display-name'), 'Grace O');
    await tester.pump();
    await _save(tester);

    expect(find.text('Could not save: No internet connection'), findsOneWidget);
    expect(find.text('route:/'), findsNothing);
    expect(find.text('Grace O'), findsOneWidget);
    expect(_saveButton(tester).onPressed, isNotNull);
  });
}
