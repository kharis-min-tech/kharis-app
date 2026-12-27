import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/firebase_service.dart';
import '../../features/onboarding/data/api_auth_repository.dart';
import '../../features/onboarding/data/api_service.dart';
import '../../features/onboarding/data/auth_repository.dart';
import '../models/user.dart';
import 'onboarding_provider.dart';
import 'cache_provider.dart';

// ── Repository providers ──────────────────────────────────────────────────────

/// HTTP client for the Kharis API's account endpoints.
final authApiProvider = Provider<AuthApi>((ref) => AuthApi());

/// Where the session is kept between launches. Overridden in tests.
final authSessionStoreProvider = Provider<AuthSessionStore>(
  (ref) => DeviceAuthSessionStore(),
);

/// Concrete Kharis API repository: exposes profile editing and device
/// registration beyond the [AuthRepository] interface.
final apiAuthRepositoryProvider = Provider<ApiAuthRepository>((ref) {
  final repo = ApiAuthRepository(
    api: ref.watch(authApiProvider),
    store: ref.watch(authSessionStoreProvider),
    readDeviceToken: ref.watch(deviceTokenReaderProvider),
  );
  ref.onDispose(repo.dispose);
  return repo;
});

/// This device's FCM token, so sign-out can remove the device from the
/// account. Null where there is no push (Firebase off). Overridden in tests.
final deviceTokenReaderProvider = Provider<Future<String?> Function()?>((ref) {
  if (!kUseFirebase) return null;
  return () async {
    try {
      return await FirebaseMessaging.instance.getToken();
    } catch (_) {
      return null;
    }
  };
});

/// Auth repository as the abstract interface used by most callers.
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return ref.watch(apiAuthRepositoryProvider);
});

// ── Auth state providers ──────────────────────────────────────────────────────

/// Reactive auth state — emits [User?] whenever login/logout happens.
final currentUserProvider = StreamProvider<User?>((ref) {
  return ref.watch(authRepositoryProvider).authStateChanges;
});

/// Synchronous auth flag derived from the stream. Safe to read in redirects.
final isAuthenticatedProvider = Provider<bool>((ref) {
  return ref
      .watch(currentUserProvider)
      .maybeWhen(data: (user) => user != null, orElse: () => false);
});

/// The uid that Firestore-backed member data is written under: notes sync,
/// collections, Favourites, feedback and RSVPs.
///
/// Always null. Sign-in is the Kharis API's now and the app holds no
/// Firebase Auth session, and the Firestore rules accept those writes only
/// from one. With no uid, notes stay on this device and the other features
/// say they are not available. Point this at the member's account once
/// those features move to the API. Tests override it to exercise the
/// Firestore repositories.
final firestoreUidProvider = Provider<String?>((ref) => null);

/// Shown where a Firestore-backed feature is turned off by
/// [firestoreUidProvider] being null.
const String kCollectionsUnavailableMessage =
    'Collections are not available yet.';
const String kFavouritesUnavailableMessage =
    'Favourites are not available yet.';
const String kFeedbackUnavailableMessage =
    'Sending feedback is not available yet.';
const String kRsvpUnavailableMessage = 'RSVPs are not available yet.';

// ── Notification preferences ──────────────────────────────────────────────────

/// One entry per FCM topic the backend actually publishes to (see
/// `KharisTopics.byPreference`, plus `announcements`, which drives the
/// opt-out `mute_announcements` topic). A toggle with no publisher behind it
/// is a promise the app cannot keep, so there is no "new sermons" switch.
const _kDefaultNotificationPrefs = <String, bool>{
  'announcements': true,
  'serviceReminders': true,
  'events': true,
  'dailyReading': true,
};

/// Notification preference toggles, kept on this device for members and
/// guests alike (the Kharis API has no field for them).
class NotificationPrefsStore {
  NotificationPrefsStore(this._prefs);

  final SharedPreferences _prefs;

  static String _key(String pref) => 'notification_pref_$pref';

  Map<String, bool> read() => Map.unmodifiable({
    for (final key in _kDefaultNotificationPrefs.keys)
      key: _prefs.getBool(_key(key)) ?? _kDefaultNotificationPrefs[key]!,
  });

  Future<void> write(Map<String, bool> prefs) async {
    for (final entry in prefs.entries) {
      if (_kDefaultNotificationPrefs.containsKey(entry.key)) {
        await _prefs.setBool(_key(entry.key), entry.value);
      }
    }
  }
}

final notificationPrefsStoreProvider = Provider<NotificationPrefsStore>(
  (ref) => NotificationPrefsStore(ref.watch(sharedPreferencesProvider)),
);

/// The notification preference toggles. Invalidate after
/// [NotificationPrefsStore.write] to re-read them.
final notificationPrefsProvider = StreamProvider<Map<String, bool>>((ref) {
  return Stream.value(ref.watch(notificationPrefsStoreProvider).read());
});
// ── Router notifier ───────────────────────────────────────────────────────────

/// [ChangeNotifier] that pings [GoRouter] whenever auth state
/// changes, causing redirect logic to re-evaluate the current location.
class RouterNotifier extends ChangeNotifier {
  RouterNotifier(this._ref) {
    // Only what [redirect] reads: signing in or out. A profile change (a
    // verified email, a new name or photo) must not refresh the router: a
    // refresh racing a screen's pop puts the popped screen back.
    _ref.listen<bool>(currentUserProvider.select(_isMember), (_, _) {
      notifyListeners();
    });
  }

  final Ref _ref;

  static bool _isMember(AsyncValue<User?> state) {
    final user = state.valueOrNull;
    return user != null && user.role != 'guest' && user.email.isNotEmpty;
  }

  /// Called by [GoRouter] on every navigation and after [notifyListeners].
  String? redirect(BuildContext context, GoRouterState state) {
    final location = state.matchedLocation;

    // One-time welcome: once onboarding is complete (or a member has signed
    // in), the '/' splash entry routes straight to Home. Only '/' is gated,
    // so "Switch Branch" (/branch-selection) and re-onboarding still work.
    // A guest session does NOT count: a fresh install must still see
    // Welcome and role selection.
    if (location == '/') {
      final completed = _ref.read(onboardingCompletedProvider);
      final member = _isMember(_ref.read(currentUserProvider));
      if (completed || member) {
        return lastTabLocation(
          _ref
              .read(cacheServiceProvider)
              .getPreference<Object?>(kLastTabKey, null),
        );
      }
    }
    return null;
  }
}

/// Preference holding the tab the member last chose, as its path.
const String kLastTabKey = 'last_tab';

/// The dashboard's tabs in nav order (see app_router.dart's shell branches
/// and the dashboard's floating nav).
const List<String> kTabPaths = [
  '/home',
  '/messages',
  '/bible',
  '/give',
  '/more',
];

/// The five-tab order from when the preference held the tab's index rather
/// than its path.
const List<String> _legacyTabPaths = [
  '/home',
  '/messages',
  // Giving was a tab then and is one again, at /give.
  '/give',
  '/calendar',
  '/more',
];

/// Where launch reopens for the saved [kLastTabKey] value: its path, or an
/// index saved by an older version read through that version's order. Home
/// when there is none, it is unknown, or it names a screen that is no longer
/// a tab (Events).
String lastTabLocation(Object? saved) {
  final path = saved is int && saved >= 0 && saved < _legacyTabPaths.length
      ? _legacyTabPaths[saved]
      : saved;
  return kTabPaths.contains(path) ? path! as String : kTabPaths.first;
}

final routerNotifierProvider = ChangeNotifierProvider<RouterNotifier>((ref) {
  return RouterNotifier(ref);
});
