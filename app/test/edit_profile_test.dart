import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kharis_app/core/services/notification_service.dart';
import 'package:kharis_app/features/onboarding/data/auth_repository.dart';
import 'package:kharis_app/features/onboarding/data/branch_repository.dart';
import 'package:kharis_app/features/settings/data/avatar_upload.dart';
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

/// A real 1×1 PNG, so the preview decodes.
final _photoBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChw'
  'GA60e6kgAAAABJRU5ErkJggg==',
);

const _uploadedUrl = 'https://pub.test/avatars/member-1/new.jpg';

class _FakeUploader implements AvatarUploader {
  final uploads = <Uint8List>[];

  /// Thrown instead of answering, when set.
  AvatarUploadException? error;

  /// Holds the upload open until completed, when set.
  Completer<void>? gate;

  @override
  Future<String> upload(Uint8List bytes) async {
    uploads.add(bytes);
    await gate?.future;
    if (error != null) throw error!;
    return _uploadedUrl;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _londonId = '6c14550b-34f2-4875-923f-04c4706108b3';
const _manchesterId = '7e2f9d10-5b3c-4c8e-8f2a-0a1b2c3d4e5f';

const _branches = [
  Branch(id: 'london', apiId: _londonId, name: 'London', subtitle: ''),
  Branch(
    id: 'manchester',
    apiId: _manchesterId,
    name: 'Manchester',
    subtitle: '',
  ),
];

final _member = User(
  id: 'member-1',
  email: 'grace@kharis.org',
  displayName: 'Grace',
  firstName: 'Grace',
  lastName: 'Oyelaran',
  role: 'member',
  phone: '+44 7700 900123',
  branch: _londonId,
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
Future<(FakeApiAuth, SharedPreferences)> _pumpWithPrefs(
  WidgetTester tester, {
  FakeApiAuth? api,
  _FakeUploader? uploader,
  List<PhotoSource>? picks,
}) async {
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
        branchesProvider.overrideWith((ref) => Stream.value(_branches)),
        notificationServiceProvider.overrideWithValue(_QuietNotifications()),
        avatarUploaderProvider.overrideWithValue(uploader ?? _FakeUploader()),
        photoPickerProvider.overrideWithValue((source) async {
          picks?.add(source);
          return _photoBytes;
        }),
        ...moreScreenOverrides(),
      ],
      child: MaterialApp.router(
        theme: KharisTheme.light(),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (fake, prefs);
}

Future<FakeApiAuth> _pump(
  WidgetTester tester, {
  FakeApiAuth? api,
  _FakeUploader? uploader,
  List<PhotoSource>? picks,
}) async => (await _pumpWithPrefs(
  tester,
  api: api,
  uploader: uploader,
  picks: picks,
)).$1;

/// Taps the avatar and picks [choice] (a `photo-*` key) in the sheet.
Future<void> _pickPhoto(
  WidgetTester tester, {
  String choice = 'photo-choose',
  bool settle = true,
}) async {
  final avatar = find.byKey(const ValueKey('profile-photo'));
  await tester.ensureVisible(avatar);
  await tester.pumpAndSettle();
  await tester.tap(avatar);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey(choice)));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
}

Future<void> _pickBranch(WidgetTester tester, String name) async {
  final row = find.byKey(const ValueKey('profile-campus-row'));
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('branch-choice-$name')));
  await tester.pumpAndSettle();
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

  testWidgets('a picked branch is sent as its API id on Save', (tester) async {
    final (api, prefs) = await _pumpWithPrefs(tester);
    expect(find.text('Kharis London'), findsOneWidget);
    expect(_saveButton(tester).onPressed, isNull);

    await _pickBranch(tester, 'Manchester');
    expect(find.text('Kharis Manchester'), findsOneWidget);
    expect(api.updates, isEmpty, reason: 'picking does not save');
    expect(_saveButton(tester).onPressed, isNotNull);

    await _save(tester);

    final update = api.updates.single;
    expect(update.branch, _manchesterId);
    expect(update.displayName, isNull);
    expect(find.text('Profile updated'), findsOneWidget);
    // This device follows the saved branch.
    expect(prefs.getString('onboarding_branch'), 'Manchester');
  });

  testWidgets('picking the current branch again is not an edit', (
    tester,
  ) async {
    await _pump(tester);
    await _pickBranch(tester, 'London');
    expect(_saveButton(tester).onPressed, isNull);
  });

  testWidgets('a branch the API does not keep is reported', (tester) async {
    final api = FakeApiAuth(_member)..ignores = {'branch'};
    final (_, prefs) = await _pumpWithPrefs(tester, api: api);
    await _pickBranch(tester, 'Manchester');
    await _save(tester);

    expect(api.updates.single.branch, _manchesterId);
    expect(find.text('Your branch could not be saved yet.'), findsOneWidget);
    // The member's choice still applies on this device.
    expect(prefs.getString('onboarding_branch'), 'Manchester');
  });

  testWidgets(
    'a branch the PATCH answer leaves out but the profile has is not reported',
    (tester) async {
      final api = FakeApiAuth(_member)..answersWithout = {'branch'};
      await _pump(tester, api: api);
      await _pickBranch(tester, 'Manchester');
      await _save(tester);

      expect(api.updates.single.branch, _manchesterId);
      expect(api.refreshes, 2, reason: 'once on open, once to re-check');
      expect(find.text('Profile updated'), findsOneWidget);
      expect(find.text('Your branch could not be saved yet.'), findsNothing);
    },
  );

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
    await tester.pump();
    await _pickPhoto(tester);
    await _save(tester);

    expect(
      find.text(
        'Profile updated, but your photo and phone number could not be '
        'saved yet.',
      ),
      findsOneWidget,
    );
  });

  group('profile photo', () {
    testWidgets('picking only previews; Save uploads, then saves the URL', (
      tester,
    ) async {
      final uploader = _FakeUploader();
      final picks = <PhotoSource>[];
      final api = await _pump(tester, uploader: uploader, picks: picks);
      expect(find.byKey(const ValueKey('photo-remove')), findsNothing);

      await _pickPhoto(tester);

      expect(picks, [PhotoSource.library]);
      expect(uploader.uploads, isEmpty, reason: 'nothing uploads until Save');
      expect(api.updates, isEmpty);
      expect(_saveButton(tester).onPressed, isNotNull);

      await _save(tester);
      expect(uploader.uploads.single, _photoBytes);
      expect(api.updates.single.photoUrl, _uploadedUrl);
      expect(find.text('Profile updated'), findsOneWidget);
    });

    testWidgets('Take a photo opens the camera', (tester) async {
      final picks = <PhotoSource>[];
      await _pump(tester, picks: picks);
      await _pickPhoto(tester, choice: 'photo-take');
      expect(picks, [PhotoSource.camera]);
    });

    testWidgets('the profile is updated only after the upload finishes', (
      tester,
    ) async {
      final uploader = _FakeUploader()..gate = Completer<void>();
      final api = await _pump(tester, uploader: uploader);
      await _pickPhoto(tester);
      final save = find.byKey(const ValueKey('profile-save'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pump();

      expect(uploader.uploads, hasLength(1));
      expect(find.bySemanticsLabel('Uploading profile photo'), findsOneWidget);
      expect(api.updates, isEmpty);

      uploader.gate!.complete();
      await tester.pumpAndSettle();
      expect(api.updates.single.photoUrl, _uploadedUrl);
    });

    testWidgets('a failed upload says why and saves nothing', (tester) async {
      final uploader = _FakeUploader()
        ..error = const AvatarUploadException('No internet connection.');
      final api = await _pump(tester, uploader: uploader);
      await tester.enterText(_field('profile-first-name'), 'Gracie');
      await tester.pump();
      await _pickPhoto(tester);
      await _save(tester);

      expect(
        find.text('Could not upload your photo. No internet connection.'),
        findsOneWidget,
      );
      expect(api.updates, isEmpty);
      // The edits stay, ready to try again.
      expect(find.text('route:/'), findsNothing);
      expect(_saveButton(tester).onPressed, isNotNull);
    });

    testWidgets('a retry after a failed update does not upload again', (
      tester,
    ) async {
      final uploader = _FakeUploader();
      final api = FakeApiAuth(_member)
        ..error = const AuthRequestException('No internet connection');
      await _pump(tester, api: api, uploader: uploader);
      await _pickPhoto(tester);
      await _save(tester);
      expect(uploader.uploads, hasLength(1));

      api.error = null;
      await _save(tester);
      expect(uploader.uploads, hasLength(1));
      expect(api.updates.last.photoUrl, _uploadedUrl);
    });

    testWidgets('a photo picked here can be removed again', (tester) async {
      await _pump(tester);
      await _pickPhoto(tester);
      expect(_saveButton(tester).onPressed, isNotNull);

      await _pickPhoto(tester, choice: 'photo-remove');
      // Back to the profile's own (no photo): nothing left to save.
      expect(_saveButton(tester).onPressed, isNull);
    });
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
