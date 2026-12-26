import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kharis_app/features/onboarding/data/api_auth_repository.dart';
import 'package:kharis_app/shared/models/user.dart';
import 'package:kharis_app/shared/providers/auth_provider.dart';
import 'package:kharis_app/shared/providers/branch_provider.dart';
import 'package:kharis_app/shared/providers/onboarding_provider.dart';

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
      ],
    );
    addTearDown(container.dispose);
    await container.read(currentUserProvider.future);
    return container;
  }

  test('a branch switch survives a failed profile write', () async {
    // The reported bug: pick a branch, reopen the app, and it silently reverts.
    // The profile write had failed, so the stale remote value won on relaunch.
    final auth = _RecordingAuth();
    final container = await settled(
      user: Stream.value(signedIn(branch: 'Bristol')),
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
    expect(auth.branches, ['Manchester'], reason: 'the push is retried');
  });

  test('the profile branch wins once the profile write has landed', () async {
    final container = await settled(
      user: Stream.value(signedIn(branch: 'Bristol')),
      localBranch: 'Manchester',
    );
    expect(await container.read(currentBranchProvider.future), 'Bristol');
  });

  test('re-emits when the profile branch changes, without a restart', () async {
    final users = StreamController<User?>();
    addTearDown(users.close);
    users.add(signedIn(branch: 'London'));
    final container = await settled(user: users.stream);

    final seen = <String?>[];
    container.listen(currentBranchProvider, (_, next) {
      if (next.hasValue) seen.add(next.value);
    }, fireImmediately: true);

    expect(await container.read(currentBranchProvider.future), 'London');

    users.add(signedIn(branch: 'Manchester'));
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
    'treats a blank profile branch as unscoped, not as a branch named ""',
    () async {
      final container = await settled(
        user: Stream.value(signedIn(branch: '   ')),
      );
      expect(await container.read(currentBranchProvider.future), isNull);
    },
  );
}
