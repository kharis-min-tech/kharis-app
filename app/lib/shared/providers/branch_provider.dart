import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_provider.dart';
import '../../features/onboarding/data/api_auth_repository.dart';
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
///      (`users/me`), when it has one.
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

  return Stream.value(_normalise(user.branch) ?? local);
});

/// Writes the member's profile branch through the Kharis API.
Future<void> _writeProfileBranch(ApiAuthRepository auth, String branch) =>
    auth.updateProfile(branch: branch);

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
      await _writeProfileBranch(ref.read(apiAuthRepositoryProvider), branch);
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

/// Persists the member's campus everywhere it is stored — SharedPreferences,
/// the FCM branch topic, and the member's API profile — then refreshes
/// [currentBranchProvider].
///
/// THE single way to change campus. Anything that changes it without going
/// through here leaves the three stores disagreeing, which is what made a
/// switch appear to revert on the next launch.
///
/// A branch is always a real branch name: "All branches" is not a member
/// choice (the Events tab keeps it as a session-only browse filter).
Future<BranchSwitchResult> setActiveBranch(WidgetRef ref, String branch) async {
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
  if (user != null && user.id.isNotEmpty && user.role != 'guest') {
    try {
      // Bounded: unacknowledged in time = sync pending, which is retried on
      // a later launch. Cleared before the write, whose success re-emits the
      // member (and so rebuilds currentBranchProvider) with the new branch.
      await onboarding.setBranchSyncPending(false);
      await _writeProfileBranch(
        ref.read(apiAuthRepositoryProvider),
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
