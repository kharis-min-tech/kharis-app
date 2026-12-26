import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kharis_app/core/services/notification_service.dart';
import 'package:kharis_app/features/onboarding/data/api_auth_repository.dart';
import 'package:kharis_app/features/onboarding/data/branch_repository.dart';
import 'package:kharis_app/shared/providers/admin_provider.dart';
import 'package:kharis_app/shared/models/user.dart';
import 'package:kharis_app/shared/providers/auth_provider.dart';
import 'package:kharis_app/shared/providers/branch_provider.dart';
import 'package:kharis_app/shared/providers/notification_provider.dart';
import 'package:kharis_app/shared/providers/onboarding_provider.dart';

/// Records topic switches instead of touching FCM.
class _RecordingNotificationService extends NotificationService {
  final switches = <({String? from, String? to})>[];

  /// When set, the topic switch never answers: a stalled FCM round trip.
  bool hang = false;

  @override
  Future<void> switchBranchTopic({String? from, String? to}) {
    switches.add((from: from, to: to));
    return hang ? Completer<void>().future : Future<void>.value();
  }
}

const _bristolId = '1c0b6a52-0d4e-4a43-9a51-6f8a3c1e2b01';
const _manchesterId = '7e2f9d10-5b3c-4c8e-8f2a-0a1b2c3d4e5f';

const _branches = [
  Branch(id: 'bristol', apiId: _bristolId, name: 'Bristol', subtitle: ''),
  Branch(
    id: 'manchester',
    apiId: _manchesterId,
    name: 'Manchester',
    subtitle: '',
  ),
];

/// Records profile branch writes instead of calling the Kharis API.
class _RecordingAuth implements ApiAuthRepository {
  final branches = <String?>[];

  @override
  Future<User> updateProfile({
    String? displayName,
    String? firstName,
    String? lastName,
    String? branch,
    String? photoUrl,
    String? phone,
    DateTime? dob,
  }) async {
    branches.add(branch);
    return User(
      id: 'user-1',
      email: 'member@kharis.org',
      displayName: 'Member',
      branch: branch,
      createdAt: DateTime(2024),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Covers the reported bug: a campus picked on the Events screen looked like it
/// stuck, then reverted on relaunch, because the choice lived in screen-local
/// state and never reached the three stores that actually persist it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const uid = 'user-1';

  User member({String? branch}) => User(
    id: uid,
    email: 'member@kharis.org',
    displayName: 'Member',
    role: 'member',
    branch: branch,
    createdAt: DateTime(2024),
  );

  /// Pumps a widget so `setActiveBranch` gets a real WidgetRef, and hands the
  /// ref back to the caller.
  Future<
    ({
      ProviderContainer container,
      WidgetRef ref,
      _RecordingNotificationService fcm,
      _RecordingAuth auth,
    })
  >
  harness(
    WidgetTester tester, {
    User? user,
    Map<String, Object> prefs = const {},
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    final sp = await SharedPreferences.getInstance();
    final fcm = _RecordingNotificationService();
    final auth = _RecordingAuth();
    late WidgetRef captured;

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(sp),
        currentUserProvider.overrideWith((ref) => Stream.value(user)),
        apiAuthRepositoryProvider.overrideWithValue(auth),
        branchesProvider.overrideWith((ref) => Stream.value(_branches)),
        notificationServiceProvider.overrideWithValue(fcm),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, _) {
            captured = ref;
            return const SizedBox();
          },
        ),
      ),
    );
    await container.read(currentUserProvider.future);
    await container.read(branchesProvider.future);
    return (container: container, ref: captured, fcm: fcm, auth: auth);
  }

  testWidgets('a campus switch survives a relaunch', (tester) async {
    final h = await harness(
      tester,
      user: member(branch: _bristolId),
      prefs: {'onboarding_branch': 'Bristol'},
    );

    final result = await setActiveBranch(h.ref, 'Manchester');
    expect(result.syncFailed, isFalse);

    // All three stores must agree, or the next launch reverts.
    final sp = await SharedPreferences.getInstance();
    expect(sp.getString('onboarding_branch'), 'Manchester');
    expect(h.auth.branches, [_manchesterId]);
    expect(h.fcm.switches.single, (from: 'Bristol', to: 'Manchester'));

    // Simulate the relaunch the owner described.
    final relaunch = await harness(
      tester,
      user: member(branch: _manchesterId),
      prefs: {'onboarding_branch': 'Manchester'},
    );
    expect(
      await relaunch.container.read(currentBranchProvider.future),
      'Manchester',
      reason: 'closing and reopening must not revert the campus',
    );
  });

  testWidgets(
    'a stalled notification topic switch never holds up the campus change',
    (tester) async {
      final h = await harness(
        tester,
        user: member(branch: _bristolId),
        prefs: {'onboarding_branch': 'Bristol'},
      );
      h.fcm.hang = true;

      // Before the fix this awaited the FCM round trip (14 s on a slow
      // Android connection) and the member sat on the branch screen.
      final result = await setActiveBranch(
        h.ref,
        'Manchester',
      ).timeout(const Duration(seconds: 2));

      expect(result.syncFailed, isFalse);
      final sp = await SharedPreferences.getInstance();
      expect(sp.getString('onboarding_branch'), 'Manchester');
      expect(h.fcm.switches.single, (from: 'Bristol', to: 'Manchester'));
    },
  );

  testWidgets('a legacy "All branches" pick reads as no branch chosen', (
    tester,
  ) async {
    final h = await harness(
      tester,
      user: member(),
      prefs: {'onboarding_branch': ''},
    );
    expect(await h.container.read(currentBranchProvider.future), isNull);
  });

  testWidgets(
    'an unsynced legacy "All branches" pick yields to the profile branch',
    (tester) async {
      final h = await harness(
        tester,
        user: member(branch: _bristolId),
        prefs: {
          'onboarding_branch': '',
          'onboarding_branch_sync_pending': true,
        },
      );
      expect(await h.container.read(currentBranchProvider.future), 'Bristol');
    },
  );
}
