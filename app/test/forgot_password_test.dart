import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/features/onboarding/data/api_auth_repository.dart';
import 'package:kharis_app/features/onboarding/data/auth_repository.dart';
import 'package:kharis_app/features/onboarding/presentation/screens/forgot_password_screen.dart';
import 'package:kharis_app/shared/providers/auth_provider.dart';
import 'package:kharis_app/shared/widgets/resend_code_button.dart';
import 'package:kharis_app/ui/components/components.dart';

/// Records reset calls; everything else is unused here.
class _FakeAuth implements ApiAuthRepository {
  final codeRequests = <String>[];
  final resets = <({String email, String code, String password})>[];

  /// Thrown by [resetPassword] when set.
  Object? resetError;

  @override
  Future<void> sendPasswordResetEmail(String email) async =>
      codeRequests.add(email.trim());

  @override
  Future<void> resetPassword({
    required String email,
    required String code,
    required String password,
  }) async {
    resets.add((email: email, code: code, password: password));
    if (resetError != null) throw resetError!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Finder _field(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(EditableText),
);

Future<_FakeAuth> _pump(WidgetTester tester, {String email = ''}) async {
  final auth = _FakeAuth();
  final router = GoRouter(
    initialLocation: '/forgot',
    routes: [
      GoRoute(
        path: '/forgot',
        builder: (_, _) => ForgotPasswordScreen(initialEmail: email),
      ),
      GoRoute(
        path: '/login',
        builder: (_, _) => const Scaffold(body: Text('route:/login')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiAuthRepositoryProvider.overrideWithValue(auth),
        authRepositoryProvider.overrideWithValue(auth),
      ],
      child: MaterialApp.router(
        theme: KharisTheme.light(),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return auth;
}

Future<void> _tap(WidgetTester tester, String key) async {
  final target = find.byKey(ValueKey(key));
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

KTextLink _resend(WidgetTester tester) =>
    tester.widget<KTextLink>(find.byKey(const ValueKey('resend-code')));

void main() {
  testWidgets('asks for a code and never says whether the email exists', (
    tester,
  ) async {
    final auth = await _pump(tester);
    await tester.enterText(_field('forgot-email'), ' grace@kharis.org ');
    await _tap(tester, 'forgot-send');

    expect(auth.codeRequests, ['grace@kharis.org']);
    expect(find.text(kResetCodeSentMessage), findsOneWidget);
    expect(find.byKey(const ValueKey('reset-code')), findsOneWidget);
  });

  testWidgets('a bad email is caught before asking', (tester) async {
    final auth = await _pump(tester);
    await tester.enterText(_field('forgot-email'), 'not-an-email');
    await _tap(tester, 'forgot-send');

    expect(auth.codeRequests, isEmpty);
    expect(find.text('Enter a valid email address'), findsOneWidget);
  });

  testWidgets('resets with the 8-digit code as text, then goes to sign-in', (
    tester,
  ) async {
    final auth = await _pump(tester, email: 'grace@kharis.org');
    await _tap(tester, 'forgot-send');

    // Leading zero kept; letters dropped by the field.
    await tester.enterText(_field('reset-code'), '0123ab4567');
    await tester.enterText(_field('reset-password'), 'newpass12');
    await tester.enterText(_field('reset-confirm'), 'newpass12');
    await _tap(tester, 'reset-submit');

    expect(auth.resets.single.email, 'grace@kharis.org');
    expect(auth.resets.single.code, '01234567');
    expect(auth.resets.single.password, 'newpass12');
    expect(find.text('route:/login'), findsOneWidget);
    expect(find.text(kPasswordResetDoneMessage), findsOneWidget);
  });

  testWidgets('checks the code length and the new password first', (
    tester,
  ) async {
    final auth = await _pump(tester, email: 'grace@kharis.org');
    await _tap(tester, 'forgot-send');

    await tester.enterText(_field('reset-code'), '1234');
    await tester.enterText(_field('reset-password'), 'short');
    await tester.enterText(_field('reset-confirm'), 'other');
    await _tap(tester, 'reset-submit');

    expect(auth.resets, isEmpty);
    expect(find.text('Enter the 8-digit code from the email'), findsOneWidget);
    expect(find.text('Password must be at least 8 characters'), findsOneWidget);
    expect(find.text('Passwords do not match'), findsOneWidget);
  });

  testWidgets('a wrong code shows the API message and stays', (tester) async {
    final auth = await _pump(tester, email: 'grace@kharis.org');
    auth.resetError = const InvalidCredentialsException(
      'Invalid or expired code',
    );
    await _tap(tester, 'forgot-send');
    await tester.enterText(_field('reset-code'), '12345678');
    await tester.enterText(_field('reset-password'), 'newpass12');
    await tester.enterText(_field('reset-confirm'), 'newpass12');
    await _tap(tester, 'reset-submit');

    expect(find.text('Invalid or expired code'), findsOneWidget);
    expect(find.text('route:/login'), findsNothing);
  });

  testWidgets('"Resend code" waits 60 seconds between sends', (tester) async {
    final auth = await _pump(tester, email: 'grace@kharis.org');
    await _tap(tester, 'forgot-send');
    expect(auth.codeRequests, hasLength(1));

    // Just sent: disabled, with the time left.
    expect(_resend(tester).onTap, isNull);
    expect(find.text('Resend code in 1:00'), findsOneWidget);

    await tester.pump(const Duration(seconds: 59));
    expect(_resend(tester).onTap, isNull);
    expect(find.text('Resend code in 0:01'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    expect(_resend(tester).onTap, isNotNull);

    await _tap(tester, 'resend-code');
    expect(auth.codeRequests, hasLength(2));
    expect(_resend(tester).onTap, isNull, reason: 'cooling down again');
    // Let the cooldown timer finish so the test ends cleanly.
    await tester.pump(kResendCooldown);
  });

  testWidgets('"Use a different email" goes back to the first step', (
    tester,
  ) async {
    await _pump(tester, email: 'grace@kharis.org');
    await _tap(tester, 'forgot-send');
    await _tap(tester, 'forgot-change-email');

    expect(find.byKey(const ValueKey('forgot-email')), findsOneWidget);
    expect(find.byKey(const ValueKey('reset-code')), findsNothing);
  });
}
