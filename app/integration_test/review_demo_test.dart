// App Review demo: one recorded walk through the real app against the live
// backends, for Apple's Guideline 2.1 request (launch, typical use,
// registration, login, password reset screen, account deletion).
//
// Run (from app/):   scripts/record_review_demo.sh
//
// Unlike the e2e journeys no platform channel is faked: Give opens the real
// giving page and the account is really created and then deleted through
// the app. Friends is off, as in a release build. The demo account's
// email and password come from --dart-define and are never printed.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:kharis_app/core/services/notification_service.dart'
    show kharisMessengerKey;
import 'package:kharis_app/features/friends/providers/friends_providers.dart';
import 'package:kharis_app/features/home/data/moment_preview_player.dart';
import 'package:kharis_app/features/home/presentation/screens/home_screen.dart';
import 'package:kharis_app/features/messages/presentation/message_list.dart';
import 'package:kharis_app/features/onboarding/data/api_auth_repository.dart';
import 'package:kharis_app/features/onboarding/presentation/screens/branch_selection_screen.dart';
import 'package:kharis_app/features/onboarding/presentation/screens/forgot_password_screen.dart';
import 'package:kharis_app/features/onboarding/presentation/screens/login_screen.dart';
import 'package:kharis_app/features/onboarding/presentation/screens/register_screen.dart';
import 'package:kharis_app/features/onboarding/presentation/screens/splash_screen.dart';
import 'package:kharis_app/features/onboarding/presentation/screens/verify_email_screen.dart';
import 'package:kharis_app/features/settings/presentation/screens/edit_profile_screen.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import 'support/actions.dart';
import 'support/harness.dart';
import 'support/live_data.dart';

const _email = String.fromEnvironment('DEMO_EMAIL');
const _password = String.fromEnvironment('DEMO_PASSWORD');

/// A beat for the viewer: long enough to read the screen.
Future<void> _beat(WidgetTester t, [int seconds = 2]) =>
    pumpFor(t, Duration(seconds: seconds));

void _step(String what) => debugPrint('KSTEP:$what');

/// Types [text] into the field with [key], one visible field at a time.
Future<void> _type(WidgetTester t, String key, String text) async {
  final field = find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.byType(EditableText),
  );
  await ensureCentred(t, field);
  await t.tap(field, warnIfMissed: false);
  await pumpFor(t, const Duration(milliseconds: 300));
  await t.enterText(field, text);
  await pumpFor(t, const Duration(milliseconds: 600));
}

Future<void> _hideKeyboard(WidgetTester t) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await pumpFor(t, const Duration(milliseconds: 700));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'App Review demo',
    timeout: const Timeout(Duration(minutes: 20)),
    (t) async {
      if (_email.isEmpty || _password.length < 8) {
        fail('DEMO_EMAIL and DEMO_PASSWORD (8+ characters) are required');
      }
      debugFriendsModeOverride = FriendsMode.off;
      // The simulator's web view cannot start YouTube embeds in time: Home's
      // Moments show their stills instead of playing previews.
      debugMomentsAutoPreview = false;
      await bootstrapOnce();
      final j = Journey('demo', t);
      await DeviceAuthSessionStore().clear();

      // ── 1. Launch and onboarding ─────────────────────────────────────────
      _step('launch');
      await j.launch(onboarded: false);
      await pumpUntilFound(t, find.byType(SplashScreen));
      await _beat(t, 3);
      await t.tap(find.text('Get started'), warnIfMissed: false);
      await pumpUntilFound(t, find.byKey(const ValueKey('first-latest-0')));
      await _beat(t);
      await tapVisible(t, find.byKey(const Key('first-skip')));
      await pumpUntilFound(t, find.text('How are you connected to Kharis?'));
      await _beat(t);
      await t.tap(find.text('Member'), warnIfMissed: false);
      await pumpUntilFound(t, find.byType(BranchSelectionScreen));
      await _beat(t);
      final branches = await studioBranches();
      final london = branches.firstWhere(
        (b) => b.name == 'London',
        orElse: () => branches.first,
      );
      await chooseBranchInPicker(j, london);
      await pumpUntilFound(t, find.byType(HomeScreen), reason: 'Home');
      _step('home');
      await _beat(t, 4);
      final homeScroll = verticalScrollableIn(find.byType(HomeScreen));
      for (var i = 0; i < 3; i++) {
        await t.drag(homeScroll, const Offset(0, -300), warnIfMissed: false);
        await _beat(t);
      }
      await t.drag(homeScroll, const Offset(0, 1200), warnIfMissed: false);
      await _beat(t);

      // ── 2. Messages: play a sermon ───────────────────────────────────────
      _step('messages');
      await openMessagesReset(j);
      await waitArchiveHydrated(j);
      await _beat(t);
      final counts = j.c.read(categoryCountsProvider);
      final theme =
          (counts.entries.where((e) => e.key != 'All').toList()
                ..sort((a, b) => b.value.compareTo(a.value)))
              .first
              .key;
      await tapVisible(
        t,
        find.descendant(of: messagesTabs, matching: find.text('Themes')),
      );
      await _beat(t);
      final group = find.byKey(ValueKey('group-$theme'));
      await scrollUntilFound(t, group, scrollable: messagesScroll);
      await tapVisible(t, group);
      final themeList = find.byType(MessageListScreen);
      await pumpUntilFound(t, themeList);
      await _beat(t);
      final first = t
          .widget<MessageListScreen>(themeList)
          .sermons
          .firstWhere((s) => s.hasAudio);
      final row = find.descendant(
        of: themeList,
        matching: find.byKey(ValueKey(first.id)),
      );
      await scrollUntilFound(
        t,
        row,
        scrollable: verticalScrollableIn(themeList),
      );
      await tapVisible(t, row);
      await pumpUntilFound(t, player, reason: 'player opens');
      _step('playing');
      await _beat(t, 8);
      await closePlayer(t);
      await _beat(t);
      await goBack(t);
      await _beat(t);

      // ── 3. Bible, events and giving ──────────────────────────────────────
      // No Bible step: it needs the YouVersion key, which this machine
      // does not have (the App Store build gets it from CI).
      _step('events');
      await openEvents(t);
      await _beat(t, 4);
      await goBack(t);
      _step('give');
      await openGive(t);
      await _beat(t, 4);
      await goBack(t);
      await _beat(t);

      // ── 4. Register, verify email (skipped), profile ─────────────────────
      _step('register');
      await openMoreRow(t, 'Sign in');
      await pumpUntilFound(t, find.byType(LoginScreen));
      await _beat(t);
      await tapVisible(t, find.text('Register'));
      await pumpUntilFound(t, find.byType(RegisterScreen));
      await _beat(t);
      await _type(t, 'register-display-name', 'App Review');
      await _type(t, 'register-first-name', 'App');
      await _type(t, 'register-last-name', 'Review');
      await _type(t, 'register-email', _email);
      await _type(t, 'register-password', _password);
      await _type(t, 'register-confirm', _password);
      await _hideKeyboard(t);
      // A message bar at the bottom can take the tap: clear it, and tap
      // again if sign-up did not start.
      kharisMessengerKey.currentState?.clearSnackBars();
      await pumpFor(t, const Duration(milliseconds: 600));
      final submit = find.byKey(const ValueKey('register-submit'));
      for (var tries = 0; tries < 3; tries++) {
        await tapVisible(t, submit);
        final started = await pumpUntil(
          t,
          () =>
              find.byType(Dialog).evaluate().isNotEmpty ||
              find.byType(CircularProgressIndicator).evaluate().isNotEmpty ||
              find.byType(VerifyEmailScreen).evaluate().isNotEmpty ||
              find.byType(RegisterScreen).evaluate().isEmpty,
          timeout: const Duration(seconds: 4),
        );
        if (started) break;
        debugPrint('KNOTE:demo:Create account tap did not start sign-up');
      }
      await pumpUntilFound(
        t,
        find.byType(VerifyEmailScreen),
        timeout: const Duration(seconds: 60),
        reason: 'account created',
      );
      _step('verify-email');
      await _beat(t, 4);
      await tapVisible(t, find.byKey(const ValueKey('verify-skip')));
      await pumpUntilFound(t, find.byType(HomeScreen));
      await _beat(t, 3);

      _step('profile');
      await tapNav(t, 'More');
      await _beat(t, 3);
      await tapVisible(t, find.byKey(const Key('more-profile-card')));
      await pumpUntilFound(t, find.byType(EditProfileScreen));
      await _beat(t, 3);
      await _type(t, 'profile-phone', '+44 7700 900123');
      await _hideKeyboard(t);
      await tapVisible(t, find.byKey(const ValueKey('profile-save')));
      await _beat(t, 4);
      if (find.byType(EditProfileScreen).evaluate().isNotEmpty) await goBack(t);
      await _beat(t);

      // ── 5. Notifications ─────────────────────────────────────────────────
      _step('notifications');
      await tapNav(t, 'Home');
      await _beat(t);
      await tapVisible(t, find.byKey(const Key('home-bell')));
      await _beat(t, 4);
      await goBack(t);
      await _beat(t);

      // ── 6. Sign out, forgot password, sign in ────────────────────────────
      _step('sign-out');
      await openMoreRow(t, 'Sign out');
      await _beat(t);
      final dialogSignOut = find.descendant(
        of: find.byType(Dialog),
        matching: find.text('Sign out'),
      );
      if (dialogSignOut.evaluate().isNotEmpty) {
        await tapVisible(t, dialogSignOut.last);
      }
      await _beat(t, 3);

      _step('sign-in');
      await openMoreRow(t, 'Sign in');
      await pumpUntilFound(t, find.byType(LoginScreen));
      await _beat(t);
      await tapVisible(t, find.text('Forgot password?'));
      await pumpUntilFound(t, find.byType(ForgotPasswordScreen));
      _step('forgot-password');
      await _beat(t, 4);
      await goBack(t);
      await pumpUntilFound(t, find.byType(LoginScreen));
      final login = find.byType(LoginScreen);
      final fields = find.descendant(
        of: login,
        matching: find.byType(EditableText),
      );
      await t.enterText(fields.at(0), _email);
      await pumpFor(t, const Duration(milliseconds: 600));
      await t.enterText(fields.at(1), _password);
      await _hideKeyboard(t);
      await tapVisible(
        t,
        find.descendant(of: login, matching: find.text('Sign in')).last,
      );
      await pumpUntil(
        t,
        () => find.byType(LoginScreen).evaluate().isEmpty,
        timeout: const Duration(seconds: 45),
      );
      await _beat(t, 3);

      // ── 7. Delete the account ────────────────────────────────────────────
      _step('delete-account');
      await tapNav(t, 'More');
      await _beat(t);
      await tapVisible(t, find.byKey(const Key('more-profile-card')));
      await pumpUntilFound(t, find.byType(EditProfileScreen));
      await _beat(t);
      await scrollUntilFound(
        t,
        find.text('Delete account'),
        scrollable: verticalScrollableIn(find.byType(EditProfileScreen)),
      );
      await _beat(t);
      await tapVisible(t, find.text('Delete account'));
      await pumpUntilFound(
        t,
        find.byKey(const ValueKey('delete-account-password')),
      );
      await _beat(t, 4);
      await _type(t, 'delete-account-password', _password);
      await _hideKeyboard(t);
      await tapVisible(
        t,
        find.descendant(
          of: find.byType(KDestructiveButton),
          matching: find.text('Delete account'),
        ),
      );
      await pumpUntilFound(
        t,
        find.byType(SplashScreen),
        timeout: const Duration(seconds: 45),
        reason: 'Welcome after deletion',
      );
      _step('deleted');
      await _beat(t, 5);

      // Clean up after the recording.
      await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
      debugFriendsModeOverride = null;
      debugMomentsAutoPreview = true;
      await j.unmount();
      _step('done');
    },
  );
}
