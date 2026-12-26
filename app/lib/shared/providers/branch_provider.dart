import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'admin_provider.dart';
import 'auth_provider.dart';
import '../../features/onboarding/data/api_auth_repository.dart';
import '../../features/onboarding/data/branch_repository.dart';
import 'onboarding_provider.dart';
import '../../features/onboarding/data/onboarding_repository.dart';
import 'notification_provider.dart';

/// Normalises a stored branch name: blank/whitespace-only becomes `null` so
/// callers get a single "not chosen" sentinel instead of three of them.
String? _normalise(String? raw) {
  final trimmed = raw?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  return trimmed;
}

final _uuidPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);

/// The Kharis API id of the branch named [name], which is what the member's
/// profile stores. Null when [branches] is not loaded or has no such branch.
String? branchApiIdFor(List<Branch>? branches, String name) {
  for (final branch in branches ?? const <Branch>[]) {
    if (branch.name == name) return branch.apiId;
  }
  return null;
}

/// The branch name a profile `branch` value refers to. The profile holds the
/// branch's API id; a slug or a name (from before ids were stored) is read
/// too. An id that [branches] does not know (the list is not loaded yet, or
/// the branch is gone) is null, so the caller falls back to the choice saved
/// on the device rather than scoping content to an id.
String? branchNameFor(List<Branch>? branches, String? value) {
  final v = _normalise(value);
  if (v == null) return null;
  for (final branch in branches ?? const <Branch>[]) {
    if (branch.apiId == v || branch.id == v || branch.name == v) {
      return branch.name;
    }
  }
  return _uuidPattern.hasMatch(v) ? null : v;
}

/// The API id for a profile `branch` value that may be an id, a slug or a
/// name. An id [branches] does not know is returned as is; an unknown name
/// or slug is null.
String? branchApiIdOf(List<Branch>? branches, String? value) {
  final v = _normalise(value);
  if (v == null) return null;
  for (final branch in branches ?? const <Branch>[]) {
    if (branch.apiId == v || branch.id == v || branch.name == v) {
      return branch.apiId;
    }
  }
  return _uuidPattern.hasMatch(v) ? v : null;
}

/// Firestore handle for the content and member-data repositories,
/// overridable in tests.
final firestoreProvider = Provider<FirebaseFirestore>(
  (ref) => FirebaseFirestore.instance,
);

/// The member's chosen branch name, used to scope content (events,
/// announcements, giving, venue details). `null` means no branch is chosen
/// yet; legacy "All branches" picks (stored as `''`) read as not chosen too.
/// Home's scope while none is chosen is [homeBranchProvider].
///
/// Resolution order:
///   1. The signed-in member's profile branch from the Kharis API
///      (`users/me`), stored as the branch's API id and turned back into its
///      name with [branchesProvider].
///   2. The onboarding choice persisted in SharedPreferences, which is written
///      for every user including guests and signed-out sessions.
///
/// Invalidate this provider after writing the branch, e.g. from the branch
/// selection flow; [setActiveBranch] does.
final currentBranchProvider = StreamProvider<String?>((ref) {
  // `select` so a bare AsyncLoading -> AsyncData transition that leaves the
  // user unchanged does not rebuild this provider (and, in tests, discard
  // the pending `.future` completer).
  final user = ref.watch(currentUserProvider.select((a) => a.valueOrNull));
  final onboarding = ref.watch(onboardingRepositoryProvider);
  final local = _normalise(onboarding.selectedBranch);

  // Guests and signed-out sessions have no profile; the locally persisted
  // onboarding choice is authoritative for them.
  if (user == null || user.id.isEmpty || user.role == 'guest') {
    return Stream.value(local);
  }

  // The member picked a campus but the profile write did not land. Trust the
  // explicit local choice over the stale remote value — otherwise reopening
  // the app silently reverts them — and retry the push in the background.
  if (onboarding.branchSyncPending && local != null) {
    _retryBranchPush(ref, local, onboarding);
    return Stream.value(local);
  }

  // Rebuilt when the branch list arrives, which an id needs to become a name.
  final branches = ref.watch(branchesProvider.select((a) => a.valueOrNull));
  return Stream.value(branchNameFor(branches, user.branch) ?? local);
});

/// Writes the member's profile branch through the Kharis API, as the API id
/// of the branch named [branch]. Throws when the id is not known yet (the
/// branch list has not loaded), which leaves the change pending.
Future<void> _writeProfileBranch(
  ApiAuthRepository auth,
  List<Branch>? branches,
  String branch,
) {
  final id = branchApiIdFor(branches, branch);
  if (id == null) {
    throw StateError('No Kharis API id known for branch "$branch"');
  }
  return auth.updateProfile(branch: id);
}

/// Best-effort re-push of a campus that never reached the profile.
///
/// Runs off the provider build and swallows every failure by design: if the
/// network is down, the API refuses, or the container has been disposed, the
/// pending flag simply stays set, the local choice keeps winning, and the
/// next launch tries again. Letting this throw would take down branch
/// scoping for the whole app to fix a background sync.
void _retryBranchPush(Ref ref, String branch, OnboardingRepository onboarding) {
  scheduleMicrotask(() async {
    try {
      final user = ref.read(currentUserProvider).valueOrNull;
      if (user == null || user.id.isEmpty) return;
      // Cleared first: a successful write re-emits the member, which
      // rebuilds currentBranchProvider, and a still-set flag would retry
      // again from there.
      await onboarding.setBranchSyncPending(false);
      await _writeProfileBranch(
        ref.read(apiAuthRepositoryProvider),
        ref.read(branchesProvider).valueOrNull,
        branch,
      );
    } catch (_) {
      // Pending again; retried on a later launch.
      await onboarding.setBranchSyncPending(true).catchError((_) => false);
    }
  });
}

/// Outcome of [setActiveBranch].
@immutable
class BranchSwitchResult {
  const BranchSwitchResult({required this.syncFailed});

  /// Local preference and FCM topic landed, but the profile write did not.
  /// The choice is still in effect on this device and will be retried.
  final bool syncFailed;
}

/// Persists the member's campus everywhere it is stored — SharedPreferences
/// and the FCM branch topic by name, the member's API profile by branch id —
/// then refreshes
/// [currentBranchProvider].
///
/// THE single way to change campus. Anything that changes it without going
/// through here leaves the three stores disagreeing, which is what made a
/// switch appear to revert on the next launch.
///
/// A branch is always a real branch name: "All branches" is not a member
/// choice (the Events tab keeps it as a session-only browse filter).
///
/// [writeProfile] false skips the profile write, for a caller that has just
/// saved the branch to the profile itself (Edit profile's Save).
Future<BranchSwitchResult> setActiveBranch(
  WidgetRef ref,
  String branch, {
  bool writeProfile = true,
}) async {
  final onboarding = ref.read(onboardingRepositoryProvider);
  final previous = onboarding.selectedBranch;

  // Local first: it cannot fail, so the choice is never lost to the network.
  await onboarding.setSelectedBranch(branch);

  // The FCM topic move is a network round trip (14 s seen on a slow
  // connection), so it must never hold the member on the branch screen. A
  // move that fails is retried on the next launch, where
  // notificationTopicSyncProvider re-subscribes the branch topic and leaves
  // the stored old one.
  unawaited(
    ref
        .read(notificationServiceProvider)
        .switchBranchTopic(from: previous, to: branch)
        .catchError((Object e) => debugPrint('switchBranchTopic: $e')),
  );

  var syncFailed = false;
  final user = ref.read(currentUserProvider).valueOrNull;
  if (writeProfile &&
      user != null &&
      user.id.isNotEmpty &&
      user.role != 'guest') {
    try {
      // Bounded: unacknowledged in time = sync pending, which is retried on
      // a later launch. Cleared before the write, whose success re-emits the
      // member (and so rebuilds currentBranchProvider) with the new branch.
      await onboarding.setBranchSyncPending(false);
      await _writeProfileBranch(
        ref.read(apiAuthRepositoryProvider),
        ref.read(branchesProvider).valueOrNull,
        branch,
      ).timeout(profileSyncTimeout);
    } catch (_) {
      syncFailed = true;
      await onboarding.setBranchSyncPending(true);
    }
  }

  ref.invalidate(currentBranchProvider);
  // Wait for the fresh value, so the screen the member lands on (Home, right
  // after onboarding) opens on the new branch. Until then the reload still
  // carries the old value, which right after onboarding is "no branch".
  try {
    await ref.read(currentBranchProvider.future).timeout(profileSyncTimeout);
  } on Object catch (_) {
    // Settles on its own; the choice is already stored.
  }
  return BranchSwitchResult(syncFailed: syncFailed);
}

/// How long [setActiveBranch] waits for the profile write to be acknowledged.
@visibleForTesting
Duration profileSyncTimeout = const Duration(seconds: 6);
