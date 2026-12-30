import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kharis_app/core/services/notification_service.dart';
import 'package:kharis_app/features/onboarding/data/auth_repository.dart';
import 'package:kharis_app/features/onboarding/presentation/screens/login_screen.dart';
import 'package:kharis_app/features/onboarding/presentation/screens/register_screen.dart';
import 'package:kharis_app/shared/models/user.dart';
import 'package:kharis_app/shared/providers/auth_provider.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/shared/providers/notification_provider.dart';
import 'package:kharis_app/shared/providers/onboarding_provider.dart';
import 'package:kharis_app/theme/kharis_theme.dart';

import 'support/fake_cache_service.dart';

final _member = User(
  id: 'u-1',
  email: 'grace@kharis.org',
  displayName: 'Grace',
  role: 'user',
  isEmailVerified: false,
  createdAt: DateTime(2025),
);

class _SignUpAuth implements AuthRepository {
  int registers = 0;

  @override
  Future<User> register({
    required String email,
    required String password,
    required String displayName,
    String? firstName,
    String? lastName,
  }) async {
    registers++;
    return _member;
  }

  @override
  Future<User> login(String email, String password) async => _member;
  @override
  Future<User> loginAsGuest() => throw UnimplementedError();
  @override
  Future<void> logout() async {}
  @override
  Future<void> sendPasswordResetEmail(String email) async {}
  @override
  bool get usesPasswordSignIn => true;
  @override
  Future<void> deleteAccount({String? password}) async {}
  @override
  User? get currentUser => null;
  @override
  bool get isAuthenticated => false;
  @override
  Stream<User?> get authStateChanges => const Stream.empty();
}

class _QuietNotifications extends NotificationService {
  @override
  Future<void> switchBranchTopic({String? from, String? to}) async {}
}

Future<void> _type(WidgetTester tester, String key, String text) async {
  final field = find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.byType(EditableText),
  );
  await tester.ensureVisible(field);
  await tester.enterText(field, text);
}

void main() {
  testWidgets(
    'Sign in > Register: a new account goes on to Verify email, not Home',
    (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      // A branch picked during onboarding: saving it after sign-up awaits,
      // which is when the sign-in screen underneath used to take over.
      SharedPreferences.setMockInitialValues(<String, Object>{
        'onboarding_branch': 'London',
      });
      final prefs = await SharedPreferences.getInstance();
      final auth = _SignUpAuth();
      final router = GoRouter(
        initialLocation: '/login',
        routes: [
          GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
          GoRoute(path: '/register', builder: (_, _) => const RegisterScreen()),
          GoRoute(
            path: '/verify-email',
            builder: (_, _) =>
                const Scaffold(body: Text('route:/verify-email')),
          ),
          GoRoute(
            path: '/home',
            builder: (_, _) => const Scaffold(body: Text('route:/home')),
          ),
        ],
      );
      addTearDown(router.dispose);
      // Every place the app goes. The sign-in screen under Register used to
      // send the new member to Home mid sign-up; on a device that closed
      // Register before it saved the branch and opened Verify email.
      final visited = <String>[];
      router.routerDelegate.addListener(
        () => visited.add(router.routerDelegate.currentConfiguration.uri.path),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            cacheServiceProvider.overrideWithValue(FakeCacheService()),
            authRepositoryProvider.overrideWithValue(auth),
            notificationServiceProvider.overrideWithValue(
              _QuietNotifications(),
            ),
          ],
          child: MaterialApp.router(
            theme: KharisTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Register'));
      await tester.tap(find.text('Register'));
      await tester.pumpAndSettle();
      expect(find.byType(RegisterScreen), findsOneWidget);

      await _type(tester, 'register-display-name', 'Grace');
      await _type(tester, 'register-email', 'grace@kharis.org');
      await _type(tester, 'register-password', 'Password123');
      await _type(tester, 'register-confirm', 'Password123');
      final submit = find.byKey(const ValueKey('register-submit'));
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();

      expect(auth.registers, 1);
      expect(find.text('route:/verify-email'), findsOneWidget);
      expect(find.text('route:/home'), findsNothing);
      expect(visited, isNot(contains('/home')));
      expect(tester.takeException(), isNull);
    },
  );
}
