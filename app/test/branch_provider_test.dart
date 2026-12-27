import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kharis_app/features/onboarding/data/api_auth_repository.dart';
import 'package:kharis_app/features/onboarding/data/branch_repository.dart';
import 'package:kharis_app/shared/providers/admin_provider.dart';
import 'package:kharis_app/shared/models/user.dart';
import 'package:kharis_app/shared/providers/auth_provider.dart';
import 'package:kharis_app/shared/providers/branch_provider.dart';
import 'package:kharis_app/shared/providers/onboarding_provider.dart';

const _londonId = '6c14550b-34f2-4875-923f-04c4706108b3';
const _bristolId = '1c0b6a52-0d4e-4a43-9a51-6f8a3c1e2b01';
const _manchesterId = '7e2f9d10-5b3c-4c8e-8f2a-0a1b2c3d4e5f';

/// Branches as the Kharis API lists them: slug, API id (UUID) and name.
const _branches = [
  Branch(id: 'london', apiId: _londonId, name: 'London', subtitle: ''),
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

/// Regression coverage for branch scoping: the member's profile branch (from
/// the Kharis API) against the choice persisted on the device.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const uid = 'user-1';

  User signedIn({String? branch}) => User(
    id: uid,
    email: 'member@kharis.org',
    displayName: 'Member',
    role: 'member',
    branch: branch,
    createdAt: DateTime(2024),
  );

  /// Builds a container and lets auth settle first, mirroring app startup:
  /// content providers are only read once the auth state has resolved.
  Future<ProviderContainer> settled({
    required Stream<User?> user,
    String? localBranch,
    bool branchSyncPending = false,
    _RecordingAuth? auth,
  }) async {
    SharedPreferences.setMockInitialValues({
      'onboarding_branch': ?localBranch,
      if (branchSyncPending) 'onboarding_branch_sync_pending': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        currentUserProvider.overrideWith((ref) => user),
        apiAuthRepositoryProvider.overrideWithValue(auth ?? _RecordingAuth()),
        branchesProvider.overrideWith((ref) => Stream.value(_branches)),
      ],
    );
    addTearDown(container.dispose);
    await container.read(currentUserProvider.future);
    await container.read(branchesProvider.future);
    return container;
  }

  test('a branch switch survives a failed profile write', () async {
    // The reported bug: pick a branch, reopen the app, and it silently reverts.
    // The profile write had failed, so the stale remote value won on relaunch.
    final auth = _RecordingAuth();
    final container = await settled(
      user: Stream.value(signedIn(branch: _bristolId)),
      localBranch: 'Manchester',
      branchSyncPending: true,
      auth: auth,
    );

    expect(
      await container.read(currentBranchProvider.future),
      'Manchester',
      reason: 'the unsynced local choice must beat the stale remote branch',
    );
    await pumpEventQueue();
    expect(auth.branches, [_manchesterId], reason: 'the push is retried');
  });

  test('the profile branch wins once the profile write has landed', () async {
    final container = await settled(
      user: Stream.value(signedIn(branch: _bristolId)),
      localBranch: 'Manchester',
    );
    expect(await container.read(currentBranchProvider.future), 'Bristol');
  });

  test('re-emits when the profile branch changes, without a restart', () async {
    final users = StreamController<User?>();
    addTearDown(users.close);
    users.add(signedIn(branch: _londonId));
    final container = await settled(user: users.stream);

    final seen = <String?>[];
    container.listen(currentBranchProvider, (_, next) {
      if (next.hasValue) seen.add(next.value);
    }, fireImmediately: true);

    expect(await container.read(currentBranchProvider.future), 'London');

    users.add(signedIn(branch: _manchesterId));
    await Future<void>.delayed(const Duration(milliseconds: 50));

    // The switch must reach subscribers with no restart and no re-login.
    expect(seen.last, 'Manchester');
  });

  test('guests fall back to the persisted onboarding choice', () async {
    final container = await settled(
      user: Stream.value(
        User(
          id: ApiAuthRepository.guestId,
          email: '',
          displayName: 'Guest',
          role: 'guest',
          createdAt: DateTime(2024),
        ),
      ),
      localBranch: 'Brighton',
    );

    // Guests have no profile, so the local choice is the only source.
    expect(await container.read(currentBranchProvider.future), 'Brighton');
  });

  test('signed-out sessions still scope to the local choice', () async {
    final container = await settled(
      user: Stream.value(null),
      localBranch: 'Accra',
    );
    expect(await container.read(currentBranchProvider.future), 'Accra');
  });

  test(
    'falls back to the local choice when the profile has no branch',
    () async {
      final container = await settled(
        user: Stream.value(signedIn()),
        localBranch: 'Luton',
      );
      expect(await container.read(currentBranchProvider.future), 'Luton');
    },
  );

  test(
    'a profile branch id the list does not know falls back to local',
    () async {
      final container = await settled(
        user: Stream.value(
          signedIn(branch: '00000000-0000-4000-8000-000000000000'),
        ),
        localBranch: 'London',
      );
      expect(await container.read(currentBranchProvider.future), 'London');
    },
  );

  test('a profile branch saved as a name still reads', () async {
    final container = await settled(
      user: Stream.value(signedIn(branch: 'Bristol')),
      localBranch: 'London',
    );
    expect(await container.read(currentBranchProvider.future), 'Bristol');
  });

  group('branch id mapping', () {
    test('a name maps to its API id, and back', () {
      expect(branchApiIdFor(_branches, 'Manchester'), _manchesterId);
      expect(branchNameFor(_branches, _manchesterId), 'Manchester');
      expect(branchNameFor(_branches, 'manchester'), 'Manchester');
    });

    test('unknown or unloaded is null for ids', () {
      expect(branchApiIdFor(null, 'London'), isNull);
      expect(branchApiIdFor(_branches, 'Atlantis'), isNull);
      expect(branchNameFor(null, _londonId), isNull);
    });
  });

  test(
    'treats a blank profile branch as unscoped, not as a branch named ""',
    () async {
      final container = await settled(
        user: Stream.value(signedIn(branch: '   ')),
      );
      expect(await container.read(currentBranchProvider.future), isNull);
    },
  );
}
