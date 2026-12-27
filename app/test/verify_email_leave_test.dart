import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kharis_app/features/onboarding/data/api_service.dart';
import 'package:kharis_app/features/onboarding/data/api_auth_repository.dart';
import 'package:kharis_app/features/onboarding/presentation/screens/verify_email_screen.dart';
import 'package:kharis_app/shared/models/user.dart';
import 'package:kharis_app/shared/providers/auth_provider.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/shared/providers/onboarding_provider.dart';
import 'package:kharis_app/theme/kharis_theme.dart';

import 'support/fake_cache_service.dart';

class _MemoryStore implements AuthSessionStore {
  String? token = 'tok-1';
  Map<String, dynamic>? user = User(
    id: 'u-1',
    email: 'grace@kharis.org',
    displayName: 'Grace',
    role: 'user',
    isEmailVerified: false,
    createdAt: DateTime(2025),
  ).toJson();

  @override
  Future<String?> readToken() async => token;
  @override
  Future<void> writeToken(String token) async => this.token = token;
  @override
  Future<Map<String, dynamic>?> readUser() async => user;
  @override
  Future<void> writeUser(Map<String, dynamic> user) async => this.user = user;
  @override
  Future<void> clear() async {
    token = null;
    user = null;
  }
}

Response<dynamic> _ok(Object? data) => Response<dynamic>(
  requestOptions: RequestOptions(),
  statusCode: 200,
  data: data,
);

/// The live API's replies: GET me while unverified, verify-email's
/// `data: null` success.
class _FakeApi extends AuthApi {
  @override
  Future<Response> me() async => _ok({
    'status': true,
    'data': {
      'id': 'u-1',
      'email': 'grace@kharis.org',
      'displayName': 'Grace',
      'isEmailVerified': false,
    },
  });

  @override
  Future<Response> verifyEmail(String code) async => _ok({
    'status': true,
    'message': 'Email verified successfully',
    'data': null,
  });
}

void main() {
  testWidgets(
    'a signed-in member who verifies from the reminder goes back, and stays back',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final store = _MemoryStore();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            cacheServiceProvider.overrideWithValue(FakeCacheService()),
            authApiProvider.overrideWithValue(_FakeApi()),
            authSessionStoreProvider.overrideWithValue(store),
            deviceTokenReaderProvider.overrideWithValue(null),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              // The app's router wiring: refreshed on auth changes.
              final notifier = ref.read(routerNotifierProvider);
              final router = GoRouter(
                initialLocation: '/more',
                refreshListenable: notifier,
                redirect: notifier.redirect,
                routes: [
                  GoRoute(
                    path: '/more',
                    builder: (context, _) => Scaffold(
                      body: Center(
                        child: TextButton(
                          onPressed: () => context.push('/verify-email'),
                          child: const Text('route:/more'),
                        ),
                      ),
                    ),
                  ),
                  GoRoute(
                    path: '/verify-email',
                    builder: (_, _) => const VerifyEmailScreen(),
                  ),
                ],
              );
              return MaterialApp.router(
                theme: KharisTheme.light(),
                routerConfig: router,
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('route:/more'));
      await tester.pumpAndSettle();
      expect(find.byType(VerifyEmailScreen), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('verify-code')),
        '123456',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('verify-submit')));
      await tester.pumpAndSettle();

      expect(find.byType(VerifyEmailScreen), findsNothing);
      expect(find.text('route:/more'), findsOneWidget);
      expect(store.user?['isEmailVerified'], isTrue);
    },
  );
}
