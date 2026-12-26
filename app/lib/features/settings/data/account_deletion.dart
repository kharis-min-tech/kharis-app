import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:kharis_app/features/onboarding/data/auth_repository.dart';
import 'package:kharis_app/features/onboarding/data/onboarding_repository.dart';
import 'package:kharis_app/shared/providers/auth_provider.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/shared/providers/onboarding_provider.dart';

/// Personal data this device keeps for the member.
class LocalAccountData {
  LocalAccountData(this._notesBox, this._onboarding);

  final Box<dynamic> _notesBox;
  final OnboardingRepository _onboarding;

  /// Clears notes kept on the device and the saved role and branch, so the
  /// app starts again from Welcome.
  Future<void> clear() async {
    await _notesBox.clear();
    await _onboarding.reset();
    await _onboarding.setBranchSyncPending(false);
  }
}

/// Runs an in-app account deletion end to end.
///
/// The Kharis API deletes the account and what it stores for it; this
/// device's copies go after.
class AccountDeletionService {
  AccountDeletionService({required this.auth, required this.local});

  final AuthRepository auth;
  final LocalAccountData local;

  /// Confirms [password] when given, deletes the account (which signs out),
  /// then the device's copies.
  ///
  /// Throws [InvalidCredentialsException] for a wrong password and
  /// [RecentLoginRequiredException] when the API wants a fresh sign-in;
  /// call again with the password. Safe to retry after any failure.
  Future<void> deleteAccount({String? password}) async {
    if (password != null) await auth.reauthenticate(password);
    await auth.deleteAccount();
    await local.clear();
  }
}

final localAccountDataProvider = Provider<LocalAccountData>((ref) {
  return LocalAccountData(
    ref.watch(cacheServiceProvider).notesBox,
    ref.watch(onboardingRepositoryProvider),
  );
});

final accountDeletionServiceProvider = Provider<AccountDeletionService>((ref) {
  return AccountDeletionService(
    auth: ref.watch(authRepositoryProvider),
    local: ref.watch(localAccountDataProvider),
  );
});
