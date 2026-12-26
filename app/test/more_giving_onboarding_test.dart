import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kharis_app/core/services/notification_service.dart';
import 'package:kharis_app/features/giving/data/giving_pages.dart';
import 'package:kharis_app/features/giving/presentation/screens/giving_screen.dart';
import 'package:kharis_app/features/onboarding/data/auth_repository.dart';
import 'package:kharis_app/features/onboarding/data/branch_repository.dart';
import 'package:kharis_app/features/onboarding/presentation/screens/branch_selection_screen.dart';
import 'package:kharis_app/features/onboarding/presentation/screens/login_screen.dart';
import 'package:kharis_app/features/onboarding/presentation/screens/role_selection_screen.dart';
import 'package:kharis_app/features/onboarding/presentation/widgets/role_card.dart';
import 'package:kharis_app/features/settings/presentation/screens/edit_profile_screen.dart';
import 'package:kharis_app/shared/models/campus_config.dart';
import 'package:kharis_app/shared/models/user.dart';
import 'package:kharis_app/shared/providers/admin_provider.dart';
import 'package:kharis_app/shared/providers/auth_provider.dart';
import 'package:kharis_app/shared/providers/campus_config_provider.dart';
import 'package:kharis_app/shared/providers/branch_provider.dart';
import 'package:kharis_app/shared/providers/notification_provider.dart';
import 'package:kharis_app/shared/providers/onboarding_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import 'support/fake_api_auth.dart';

// ── Fakes ─────────────────────────────────────────────────────────────────────

class _FakeAuth implements AuthRepository {
  final resetEmails = <String>[];
  int guestLogins = 0;
  bool guestFails = false;

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    resetEmails.add(email);
  }

  @override
  Future<void> logout() async {}

  @override
  Future<User> login(String email, String password) =>
      throw UnimplementedError();

  @override
  Future<User> register({
    required String email,
    required String password,
    required String displayName,
    required String role,
  }) => throw UnimplementedError();

  @override
  Future<User> loginAsGuest() async {
    guestLogins++;
    if (guestFails) throw Exception('network');
    return _guest;
  }

  @override
  bool get usesPasswordSignIn => false;

  @override
  Future<void> deleteAccount({String? password}) => throw UnimplementedError();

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

const _uid = 'member-1';

final _member = User(
  id: _uid,
  email: 'member@kharis.org',
  displayName: 'Grace Member',
  role: 'member',
  branch: 'London',
  createdAt: DateTime(2024),
);

final _guest = User(
  id: 'anon-1',
  email: '',
  displayName: 'Guest',
  role: 'guest',
  createdAt: DateTime(2024),
);

const _branches = [
  Branch(
    id: 'london',
    apiId: 'api-london',
    name: 'London',
    subtitle: 'England · Main campus',
  ),
  Branch(
    id: 'manchester',
    apiId: 'api-manchester',
    name: 'Manchester',
    subtitle: 'England',
  ),
];

/// URLs handed to url_launcher (method-channel implementation in tests).
final _launched = <String>[];

/// Full argument maps of [_launched] (launch mode flags included).
final _launchArgs = <Map<String, Object?>>[];

/// Text written to the system clipboard.
final _clipboard = <String>[];

void _mockPlatformChannels() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/url_launcher'),
    (call) async {
      if (call.method == 'launch') {
        final args = Map<String, Object?>.from(call.arguments as Map);
        _launched.add(args['url']! as String);
        _launchArgs.add(args);
      }
      return true;
    },
  );
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      _clipboard.add((call.arguments as Map)['text'] as String);
    }
    return null;
  });
}

Future<SharedPreferences> _prefs([Map<String, Object> values = const {}]) {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

List<Override> _baseOverrides({
  required SharedPreferences prefs,
  required FakeFirebaseFirestore db,
  User? user,
  AuthRepository? auth,
  FakeApiAuth? apiAuth,
  List<Branch> branches = _branches,
}) => [
  sharedPreferencesProvider.overrideWithValue(prefs),
  firestoreProvider.overrideWithValue(db),
  currentUserProvider.overrideWith((ref) => Stream.value(user)),
  branchesProvider.overrideWith((ref) => Stream.value(branches)),
  notificationServiceProvider.overrideWithValue(_QuietNotifications()),
  notificationPrefsProvider.overrideWith(
    (ref) => Stream.value(const <String, bool>{}),
  ),
  notificationPermissionProvider.overrideWith(
    (ref) async => NotificationPermission.granted,
  ),
  if (auth != null) authRepositoryProvider.overrideWithValue(auth),
  if (apiAuth != null) apiAuthRepositoryProvider.overrideWithValue(apiAuth),
];

/// Text as Give shows it. Give joins the last two words of wrapping text
/// with a non-breaking space (KharisText.noOrphan) and may lead with an
/// inline icon, so match on the words alone.
Finder _shown(String text) => find.byWidgetPredicate((w) {
  if (w is! Text) return false;
  final s = w.data ?? w.textSpan?.toPlainText(includePlaceholders: false);
  return s != null &&
      s.replaceAll(String.fromCharCode(0xA0), ' ').trim() == text;
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    _launched.clear();
    _launchArgs.clear();
    _clipboard.clear();
    _mockPlatformChannels();
  });

  group('Giving', () {
    Future<SharedPreferences> pumpGiving(
      WidgetTester tester, {
      String? branch = 'London',
      List<Branch> branches = _branches,
    }) async {
      final prefs = await _prefs({'onboarding_branch': ?branch});
      await tester.pumpWidget(
        ProviderScope(
          overrides: _baseOverrides(
            prefs: prefs,
            db: FakeFirebaseFirestore(),
            branches: branches,
          ),
          child: MaterialApp(
            theme: KharisTheme.light(),
            home: const GivingScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return prefs;
    }

    final london = kGivingPages['london']!;
    Uri launched() => Uri.parse(_launched.single);

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    testWidgets('matches the design: three ways to give, Online first, with '
        'the funds, amount, how often, Gift Aid and one Give button', (
      tester,
    ) async {
      await pumpGiving(tester);
      expect(_shown('Build God a House'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.textContaining('4242'), findsNothing);
      expect(_shown('Give'), findsOneWidget);
      // The full branch name, as kharis.org's giving list has it.
      expect(_shown('To Kharis London. Thank you for giving.'), findsOneWidget);
      for (final m in ['Online', 'Bank transfer', 'Text']) {
        expect(_shown(m), findsOneWidget);
      }

      for (final fund in GivingFund.values) {
        expect(find.byKey(Key('give-fund-${fund.name}')), findsOneWidget);
      }
      expect(find.byKey(const Key('give-fund-building')), findsOneWidget);
      // No captions under the funds.
      expect(_shown('A tenth, given first'), findsNothing);
      final tithe = tester.widget<KOptionCard>(
        find.byKey(const Key('give-fund-tithe')),
      );
      expect(tithe.selected, isTrue);
      expect(tithe.meta, isNull);
      expect(_shown('£50'), findsWidgets);
      // No line under the amount: the fund and frequency show just above
      // and below it. Screen readers still hear them with the amount.
      expect(_shown('Tithe · one-off gift'), findsNothing);
      expect(find.bySemanticsLabel('£50, Tithe, one-off gift'), findsOneWidget);
      // A pencil says the amount can be typed.
      expect(find.byKey(const Key('amount-edit')), findsOneWidget);
      for (final f in ['One-off', 'Weekly', 'Monthly']) {
        expect(_shown(f), findsOneWidget);
      }
      expect(_shown('Add Gift Aid'), findsOneWidget);

      // One primary button, 56 tall.
      final primary = find.byWidgetPredicate(
        (w) => w is KButton && w.variant == KButtonVariant.primary,
      );
      expect(primary, findsOneWidget);
      expect(find.widgetWithText(KButton, 'Give £50 now'), findsOneWidget);
      expect(tester.getSize(primary).height, KSize.cta);
    });

    testWidgets('Gift Aid starts off, and turning it on adds 25%', (
      tester,
    ) async {
      await pumpGiving(tester);
      expect(tester.widget<KSwitch>(find.byType(KSwitch)).value, isFalse);
      expect(_shown('Kharis receives'), findsOneWidget);
      expect(find.byKey(const Key('give-next-page-hint')), findsNothing);

      await tap(tester, find.byKey(const Key('give-gift-aid')));
      expect(_shown('With Gift Aid, Kharis receives'), findsOneWidget);
      expect(_shown('£62.50'), findsOneWidget);
      expect(
        _shown('On the next page, choose Yes to Claim Gift Aid.'),
        findsOneWidget,
      );
    });

    testWidgets('scripture is 2 Corinthians 9:7 itself (KJV)', (tester) async {
      await pumpGiving(tester);
      expect(
        _shown(
          '“Every man according as he purposeth in his heart, so let '
          'him give; not grudgingly, or of necessity: for God loveth a '
          'cheerful giver.”',
        ),
        findsOneWidget,
      );
      expect(_shown('2 CORINTHIANS 9:7 · KJV'), findsOneWidget);
    });

    testWidgets('says how the gift is paid, under the Give button', (
      tester,
    ) async {
      await pumpGiving(tester);
      final note = _shown(kGiveEncryptedNote);
      expect(note, findsOneWidget);
      expect(
        tester.getTopLeft(note).dy,
        greaterThan(
          tester.getBottomLeft(find.byKey(const Key('give-button'))).dy,
        ),
      );
    });

    testWidgets('Give opens the member’s branch Tithe.ly form inside the '
        'app with the fund and amount filled in; no branch picker', (
      tester,
    ) async {
      await pumpGiving(tester);
      expect(_shown('Change'), findsNothing);

      await tap(tester, find.byKey(const Key('give-button')));
      expect(
        launched(),
        Uri.parse(
          'https://give.tithe.ly/?formId=45055754-5d3e-4613-882e-460bc78e8d16'
          '&fundId=${london.funds[GivingFund.tithe]}'
          '&amount=5000&frequency=one-time',
        ),
      );
      // Safari View Controller / Custom Tabs: the page stays in the app.
      expect(_launchArgs.single['useSafariVC'], isTrue);
      expect(_launchArgs.single['universalLinksOnly'], isFalse);
    });

    testWidgets('the fund, quick amount and frequency the member picks are '
        'what the form opens on', (tester) async {
      await pumpGiving(tester);
      await tap(tester, find.byKey(const Key('give-fund-altarOfSacrifice')));
      await tap(tester, find.byKey(const Key('amount-10000')));
      await tap(tester, find.byKey(const Key('give-frequency-weekly')));
      await tap(tester, find.byKey(const Key('give-gift-aid')));

      expect(
        find.bySemanticsLabel('£100, Altar of Sacrifice, weekly'),
        findsOneWidget,
      );
      expect(_shown('Give £100 weekly'), findsOneWidget);
      expect(
        _shown('On the next page, choose Weekly, and Yes to Claim Gift Aid.'),
        findsOneWidget,
      );

      await tap(tester, find.byKey(const Key('give-button')));
      expect(launched().queryParameters, {
        'formId': london.formId,
        'fundId': london.funds[GivingFund.altarOfSacrifice],
        'amount': '10000',
      });
    });

    testWidgets('− and + step by £5', (tester) async {
      await pumpGiving(tester);
      await tap(tester, find.byKey(const Key('amount-more')));
      expect(_shown('Give £55 now'), findsOneWidget);
      await tap(tester, find.byKey(const Key('amount-less')));
      await tap(tester, find.byKey(const Key('amount-less')));
      expect(_shown('Give £45 now'), findsOneWidget);
    });

    testWidgets('tapping the amount types any amount, pence included', (
      tester,
    ) async {
      await pumpGiving(tester);
      await tap(tester, find.byKey(const Key('amount-figure')));
      await tester.enterText(find.byType(TextFormField), '1.50');
      await tester.pump();
      await tap(tester, find.byKey(const Key('give-amount-done')));

      expect(_shown('Give £1.50 now'), findsOneWidget);
      await tap(tester, find.byKey(const Key('give-button')));
      // Tithe.ly takes pence: 150 opens the form at £1.50.
      expect(launched().queryParameters['amount'], '150');
    });

    testWidgets('an amount under £1 is refused, and says why', (tester) async {
      await pumpGiving(tester);
      await tap(tester, find.byKey(const Key('amount-figure')));
      await tester.enterText(find.byType(TextFormField), '0.50');
      await tester.pump();

      expect(_shown('The smallest gift here is £1.'), findsOneWidget);
      final done = tester.widget<KButton>(
        find.byKey(const Key('give-amount-done')),
      );
      expect(done.onPressed, isNull);
    });

    testWidgets('Building fund opens into the project, word for word as '
        'kharis.org has it, and donates on its site', (tester) async {
      await pumpGiving(tester);
      await tap(tester, find.byKey(const Key('give-fund-building')));

      expect(_shown('Build God a House'), findsOneWidget);
      expect(
        _shown(
          'We are excited to be working towards purchasing our own church '
          'building. This project provides an opportunity for everyone to '
          'contribute to building God’s House through financial generosity.',
        ),
        findsOneWidget,
      );
      // The amount and Give button are for the other funds.
      expect(find.byKey(const Key('give-button')), findsNothing);

      await tap(tester, _shown('Donate towards our building project'));
      expect(_launched, [kBuildingFundUrl]);
      expect(_launchArgs.single['useSafariVC'], isTrue);
    });

    testWidgets('Bank transfer copies one detail at a time, the IBAN without '
        'spaces, or all of them', (tester) async {
      await pumpGiving(tester);
      await tap(tester, find.byKey(const Key('give-method-bank')));

      expect(_shown('Kharis Ministries'), findsOneWidget);
      expect(_shown('GB88 BUKB 2071 8280 6083 35'), findsOneWidget);
      expect(_shown('IBAN, for giving from abroad'), findsOneWidget);

      await tap(tester, _shown('20-71-82'));
      expect(_clipboard.last, '20-71-82');
      expect(_shown('Copied'), findsOneWidget);

      await tap(tester, _shown('GB88 BUKB 2071 8280 6083 35'));
      expect(_clipboard.last, 'GB88BUKB20718280608335');
      // Only the last one copied shows it.
      expect(_shown('Copied'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(_shown('Copied'), findsNothing);

      await tap(tester, find.byKey(const Key('give-copy-all')));
      expect(_clipboard.last, givingClipboardText(kBuiltInGiving));
      expect(_shown('Bank details copied'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('Text writes the KCGIVE message, £1 to £20, and opens it in '
        'Messages', (tester) async {
      await pumpGiving(tester);
      await tap(tester, find.byKey(const Key('give-method-text')));

      expect(_shown('70085'), findsOneWidget);
      expect(_shown('KCGIVE'), findsOneWidget);
      expect(_shown('£1 to £20 per text'), findsOneWidget);
      for (final v in [5, 10, 15, 20]) {
        expect(find.byKey(Key('sms-£$v')), findsOneWidget);
      }
      expect(find.byKey(const Key('sms-£1')), findsNothing);

      await tap(tester, find.byKey(const Key('sms-more')));
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '6',
      );
      await tap(tester, find.byKey(const Key('sms-£20')));
      expect(_shown('£20 is the most you can give by text'), findsOneWidget);
      final more = tester.widget<KStepButton>(
        find.byKey(const Key('sms-more')),
      );
      expect(more.onPressed, isNull);

      await tester.enterText(find.byType(TextField), '25');
      await tester.pump();
      expect(
        _shown('Text giving stops at £20. For more, give Online.'),
        findsOneWidget,
      );
      final send = tester.widget<KButton>(
        find.byKey(const Key('give-text-button')),
      );
      expect(send.onPressed, isNull);

      await tester.enterText(find.byType(TextField), '7');
      await tester.pump();
      await tap(tester, find.byKey(const Key('give-text-button')));
      expect(_launched.single, startsWith('sms:70085'));
      expect(Uri.decodeFull(_launched.single), contains('body=KCGIVE 7'));
    });

    testWidgets('Give shows a spinner while the form opens, and opens it '
        'once however often it is tapped', (tester) async {
      await pumpGiving(tester);
      final opened = Completer<bool>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/url_launcher'),
            (call) async {
              if (call.method == 'launch') {
                _launched.add((call.arguments as Map)['url'] as String);
                return opened.future;
              }
              return true;
            },
          );
      final give = find.byKey(const Key('give-button'));
      await tester.ensureVisible(give);
      await tester.tap(give);
      await tester.pump();
      expect(tester.widget<KButton>(give).loading, isTrue);
      await tester.tap(give, warnIfMissed: false);
      await tester.pump();
      expect(_launched, hasLength(1));

      opened.complete(true);
      await tester.pumpAndSettle();
      expect(tester.widget<KButton>(give).loading, isFalse);
    });

    testWidgets('the text amount stops being typed when the keyboard '
        'closes, or on a tap anywhere else', (tester) async {
      await pumpGiving(tester);
      await tap(tester, find.byKey(const Key('give-method-text')));
      final field = find.byType(TextField);
      bool focused() => tester.widget<TextField>(field).focusNode!.hasFocus;

      // Keyboard up, then closed with back or a swipe.
      await tap(tester, field);
      expect(focused(), isTrue);
      tester.view.viewInsets = const FakeViewPadding(bottom: 900);
      await tester.pump();
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pump();
      expect(focused(), isFalse);
      addTearDown(tester.view.resetViewInsets);

      // A tap outside the field.
      await tap(tester, field);
      expect(focused(), isTrue);
      await tester.tapAt(const Offset(4, 4));
      await tester.pump();
      expect(focused(), isFalse);
    });

    testWidgets('a branch kharis.org has no form for opens the kharis.org '
        'branch list', (tester) async {
      await pumpGiving(
        tester,
        branch: 'Freetown',
        branches: const [
          Branch(id: 'freetown', name: 'Freetown', subtitle: 'Sierra Leone'),
        ],
      );
      expect(find.byKey(const Key('give-fund-tithe')), findsNothing);
      expect(_shown(kGiveSecureNote), findsOneWidget);
      await tap(tester, _shown('Give to Kharis Freetown'));
      expect(_launched, [kGivingUrl]);
    });

    testWidgets('a branch that gives on its own page opens that page', (
      tester,
    ) async {
      await pumpGiving(
        tester,
        branch: 'Accra',
        branches: const [Branch(id: 'accra', name: 'Accra', subtitle: 'Ghana')],
      );
      await tap(tester, _shown('Give to Kharis Accra'));
      expect(_launched, ['https://kharis.org/ghana-giving/']);
    });

    testWidgets('a Phase 2 branch is named in full', (tester) async {
      await pumpGiving(
        tester,
        branch: 'KP2 Barking',
        branches: const [
          Branch(
            id: 'kp2-barking',
            name: 'KP2 Barking',
            subtitle: 'England',
            group: Branch.phaseTwoGroup,
          ),
        ],
      );
      expect(
        _shown('To Kharis Phase 2 Barking. Thank you for giving.'),
        findsOneWidget,
      );
    });

    testWidgets('with no branch chosen, Give opens the kharis.org branch '
        'list', (tester) async {
      await pumpGiving(tester, branch: null);
      expect(_shown('To Kharis Church. Thank you for giving.'), findsOne);
      await tap(tester, _shown('Give to Kharis Church'));
      expect(_launched, [kGivingUrl]);
    });

    test('the secure giving URL is the live giving page', () {
      expect(kGivingUrl, 'https://kharis.org/giving/');
      expect(kBuiltInGiving.url, kGivingUrl);
    });

    testWidgets('a branch account never replaces the church-wide details', (
      tester,
    ) async {
      await pumpGiving(
        tester,
        branches: const [
          Branch(
            id: 'london',
            name: 'London',
            subtitle: 'England · Main campus',
            giving: GivingDetails(
              accountName: 'Kharis London',
              accountNumber: '12345678',
            ),
          ),
        ],
      );
      await tap(tester, find.byKey(const Key('give-method-bank')));
      expect(_shown('Kharis Ministries'), findsOneWidget);
      expect(_shown('Kharis London'), findsNothing);
    });
  });

  group('Edit profile', () {
    Future<(SharedPreferences, FakeApiAuth)> pumpEdit(
      WidgetTester tester,
      User? user,
    ) async {
      final prefs = await _prefs({'onboarding_branch': 'London'});
      final api = FakeApiAuth(_member);
      await tester.pumpWidget(
        ProviderScope(
          overrides: _baseOverrides(
            prefs: prefs,
            db: FakeFirebaseFirestore(),
            user: user,
            apiAuth: api,
          ),
          child: MaterialApp(
            theme: KharisTheme.light(),
            home: const EditProfileScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (prefs, api);
    }

    testWidgets('a guest sees a sign-in prompt, not a form', (tester) async {
      await pumpEdit(tester, _guest);
      expect(find.text('Sign in to edit your profile'), findsOneWidget);
      expect(find.text('Save changes'), findsNothing);
    });

    testWidgets('signed out sees the same sign-in prompt', (tester) async {
      await pumpEdit(tester, null);
      expect(find.text('Sign in to edit your profile'), findsOneWidget);
    });

    testWidgets('a picked branch is saved as its API id', (tester) async {
      final (prefs, api) = await pumpEdit(tester, _member);
      expect(find.text('Save changes'), findsOneWidget);
      // Every field has a visible label.
      for (final label in [
        'Display name',
        'First name (optional)',
        'Last name (optional)',
        'Home branch',
        'Phone (optional)',
        'Birthday (optional)',
      ]) {
        expect(find.text(label), findsOneWidget);
      }

      await tester.tap(find.byKey(const ValueKey('profile-campus-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('branch-choice-Manchester')));
      await tester.pumpAndSettle();

      // Picking only changes the form; nothing is saved until Save.
      expect(find.text('Kharis Manchester'), findsOneWidget);
      expect(api.updates, isEmpty);
      expect(prefs.getString('onboarding_branch'), 'London');

      final save = find.byKey(const ValueKey('profile-save'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();

      // The profile stores the branch's API id, not its name, and this
      // device follows the saved branch.
      expect(api.updates.single.branch, 'api-manchester');
      expect(prefs.getString('onboarding_branch'), 'Manchester');
    });
  });

  group('Onboarding', () {
    testWidgets('Forgot password sends a reset email via the repository', (
      tester,
    ) async {
      final prefs = await _prefs();
      final auth = _FakeAuth();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            authRepositoryProvider.overrideWithValue(auth),
          ],
          child: MaterialApp(
            theme: KharisTheme.light(),
            home: const LoginScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextFormField).first,
        'grace@kharis.org',
      );
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();
      expect(find.text('Reset your password'), findsOneWidget);

      await tester.tap(find.text('Send reset link'));
      await tester.pumpAndSettle();

      expect(auth.resetEmails, ['grace@kharis.org']);
      expect(find.text('Reset your password'), findsNothing);
      expect(find.textContaining('reset link is on its way'), findsOneWidget);
    });

    testWidgets('Forgot password rejects a malformed email', (tester) async {
      final prefs = await _prefs();
      final auth = _FakeAuth();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            authRepositoryProvider.overrideWithValue(auth),
          ],
          child: MaterialApp(
            theme: KharisTheme.light(),
            home: const LoginScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('reset-email')),
        'not-an-email',
      );
      await tester.tap(find.text('Send reset link'));
      await tester.pumpAndSettle();
      expect(auth.resetEmails, isEmpty);
      expect(find.text('Enter a valid email address'), findsOneWidget);
    });

    testWidgets('sign in is the one primary button, 56 high', (tester) async {
      final prefs = await _prefs();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            theme: KharisTheme.light(),
            home: const LoginScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final primary = find.byWidgetPredicate(
        (w) => w is KButton && w.variant == KButtonVariant.primary,
      );
      expect(primary, findsOneWidget);
      expect(tester.widget<KButton>(primary).label, 'Sign in');
      expect(tester.getSize(primary).height, greaterThanOrEqualTo(KSize.cta));
    });

    testWidgets('role selection: privacy link works, no dead links or '
        'language picker', (tester) async {
      final prefs = await _prefs();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            theme: KharisTheme.light(),
            home: const RoleSelectionScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Terms of Service'), findsNothing);
      expect(find.text('English (UK)'), findsNothing);
      expect(find.byIcon(Icons.language_rounded), findsNothing);

      await tester.ensureVisible(find.text('Privacy policy'));
      await tester.tap(find.text('Privacy policy'));
      await tester.pumpAndSettle();
      expect(_launched, ['https://kharis.org/privacy-policy/']);
    });

    testWidgets('role selection offers each way in once: first-timers and '
        'visitors share New here (team review: duplicate option)', (
      tester,
    ) async {
      final prefs = await _prefs();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            theme: KharisTheme.light(),
            home: const RoleSelectionScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final titles = [
        for (final card in tester.widgetList<RoleCard>(find.byType(RoleCard)))
          card.title,
      ];
      expect(titles, ['Member', 'New here', 'Partner']);
    });

    testWidgets('Switch Branch from More keeps the onboarded role', (
      tester,
    ) async {
      // Onboarded, no stored role (e.g. signed in on a fresh install): the old
      // flow re-ran completeOnboarding and stamped role "member".
      final prefs = await _prefs({
        'onboarding_completed': true,
        'onboarding_branch': 'London',
      });
      final router = GoRouter(
        initialLocation: '/more',
        routes: [
          GoRoute(
            path: '/more',
            builder: (_, _) => const Scaffold(body: Text('More')),
          ),
          GoRoute(
            path: '/branch-selection',
            builder: (_, _) => const BranchSelectionScreen(),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: _baseOverrides(prefs: prefs, db: FakeFirebaseFirestore()),
          child: MaterialApp.router(
            theme: KharisTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      unawaited(router.push('/branch-selection'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Manchester'));
      await tester.pumpAndSettle();

      expect(prefs.getString('onboarding_branch'), 'Manchester');
      expect(prefs.containsKey('onboarding_role'), isFalse);
      expect(find.text('More'), findsOneWidget, reason: 'pops back to More');
    });

    group('Continue as guest', () {
      Future<void> pumpLogin(WidgetTester tester, _FakeAuth auth) async {
        final prefs = await _prefs();
        final router = GoRouter(
          initialLocation: '/login',
          routes: [
            GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
            GoRoute(
              path: '/branch-selection',
              builder: (_, _) => const Scaffold(body: Text('Pick a branch')),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              authRepositoryProvider.overrideWithValue(auth),
            ],
            child: MaterialApp.router(
              theme: KharisTheme.light(),
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Finder guestButton() => find.ancestor(
        of: find.text('Continue as guest'),
        matching: find.byType(KButton),
      );

      testWidgets('a tap anywhere on the button signs in and asks for a '
          'branch', (tester) async {
        final auth = _FakeAuth();
        await pumpLogin(tester, auth);
        await tester.ensureVisible(guestButton());
        // Tap the button's edge, not its label: the whole box is the target.
        final box = tester.getRect(guestButton());
        await tester.tapAt(box.centerLeft + const Offset(12, 0));
        await tester.pumpAndSettle();
        expect(auth.guestLogins, 1);
        expect(find.text('Pick a branch'), findsOneWidget);
      });

      testWidgets('a failed guest sign-in says so and re-enables the button', (
        tester,
      ) async {
        final auth = _FakeAuth()..guestFails = true;
        await pumpLogin(tester, auth);
        await tester.ensureVisible(guestButton());
        await tester.tap(guestButton());
        await tester.pumpAndSettle();
        expect(find.textContaining('Could not continue as a guest'), findsOne);
        expect(find.text('Pick a branch'), findsNothing);
        expect(tester.widget<KButton>(guestButton()).onPressed, isNotNull);
      });
    });
  });
}
