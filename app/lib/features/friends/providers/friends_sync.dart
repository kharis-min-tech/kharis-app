import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';

import 'package:kharis_app/features/plans/data/reading_plans.dart';
import 'package:kharis_app/features/plans/providers/plan_providers.dart';
import 'package:kharis_app/shared/network/api_error.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/shared/providers/campus_config_provider.dart';

import '../data/device_contacts.dart';
import '../data/friend_models.dart';
import 'friends_providers.dart';

// ── Settings ────────────────────────────────────────────────────────────────

/// The member's Friends settings: findability and sharing their progress.
/// On the Kharis API when live; kept on this phone for sample data.
final friendsSettingsProvider =
    AsyncNotifierProvider<FriendsSettingsNotifier, FriendsSettings>(
      FriendsSettingsNotifier.new,
    );

class FriendsSettingsNotifier extends AsyncNotifier<FriendsSettings> {
  static const _sampleKey = 'friends_settings_sample';

  @override
  Future<FriendsSettings> build() async {
    final mode = ref.watch(friendsModeProvider);
    if (mode == FriendsMode.live) {
      final response = await ref.watch(friendsApiProvider).settings();
      return FriendsSettings.fromApi(FriendsApiData.of(response.data));
    }
    final raw = ref
        .watch(cacheServiceProvider)
        .getPreference<Object?>(_sampleKey, null);
    if (raw is String) {
      try {
        return FriendsSettings.fromApi(jsonDecode(raw));
      } on FormatException {
        return const FriendsSettings();
      }
    }
    return const FriendsSettings();
  }

  /// Saves [next], showing it at once and putting the old settings back if
  /// the API refuses.
  Future<void> save(FriendsSettings next) async {
    final before = state.valueOrNull ?? const FriendsSettings();
    state = AsyncData(next);
    if (ref.read(friendsModeProvider) != FriendsMode.live) {
      ref
          .read(cacheServiceProvider)
          .cachePreference(_sampleKey, jsonEncode(next.toJson()));
      return;
    }
    try {
      await ref.read(friendsApiProvider).updateSettings(next.toJson());
    } catch (_) {
      state = AsyncData(before);
      rethrow;
    }
  }
}

/// `data` of a `{status, message, data}` answer body.
abstract final class FriendsApiData {
  static Object? of(Object? body) => body is Map ? body['data'] : body;
}

// ── Presence and plans ──────────────────────────────────────────────────────

/// The phone's time zone (`Europe/London`), or null when it cannot say. A
/// provider so tests can stand in for the platform.
final deviceTimeZoneProvider = FutureProvider<String?>((ref) async {
  try {
    return (await FlutterTimezone.getLocalTimezone()).identifier;
  } catch (_) {
    return null;
  }
});

/// While the friends backend is live and someone is signed in: tells it the
/// member is here (on open, and on coming back after an hour away) with
/// their time zone, and keeps their reading plan progress on it so friends
/// can see it. Watched by the app root.
final friendsSyncProvider = Provider<void>((ref) {
  if (ref.watch(friendsModeProvider) != FriendsMode.live) return;
  final member = ref.watch(friendsMemberIdProvider);
  if (member == null) return;
  final api = ref.watch(friendsApiProvider);

  DateTime? lastPresence;
  Future<void> presence() async {
    final now = DateTime.now();
    if (lastPresence != null &&
        now.difference(lastPresence!) < const Duration(hours: 1)) {
      return;
    }
    lastPresence = now;
    try {
      await api.presence(
        timeZone: await ref.read(deviceTimeZoneProvider.future),
      );
    } catch (error) {
      lastPresence = null;
      debugPrint('[friends] presence failed: ${ApiError.statusOf(error)}');
    }
  }

  unawaited(presence());
  final lifecycle = AppLifecycleListener(onResume: () => unawaited(presence()));
  ref.onDispose(lifecycle.dispose);

  final plans = ref.watch(planProgressRepositoryProvider);
  final sync = PlanProgressSync(
    read: () => plans.all.map(
      (id, p) => MapEntry(id, (started: p.started, done: p.done)),
    ),
    load: () => ref
        .read(cacheServiceProvider)
        .getPreference<Object?>('plan_progress_synced.$member', null),
    store: (value) => ref
        .read(cacheServiceProvider)
        .cachePreference('plan_progress_synced.$member', value),
    put: (id, days, started) => api.savePlanProgress(
      id,
      daysDone: days,
      length: readingPlanById(id)?.length ?? days.length,
      startedAt: started,
    ),
    delete: api.leavePlan,
  );
  void changed() => unawaited(sync.run());
  plans.changes.addListener(changed);
  ref.onDispose(() => plans.changes.removeListener(changed));
  changed();
});

/// Sends the plans that changed since the last sync, and leaves the ones
/// the member left. What was sent is remembered, so nothing is sent twice
/// and a failure is retried on the next change.
class PlanProgressSync {
  PlanProgressSync({
    required this.read,
    required this.load,
    required this.store,
    required this.put,
    required this.delete,
  });

  final Map<String, ({DateTime started, Set<int> done})> Function() read;
  final Object? Function() load;
  final void Function(String value) store;
  final Future<Object?> Function(String id, List<int> days, DateTime started)
  put;
  final Future<Object?> Function(String id) delete;

  bool _running = false;
  bool _again = false;

  Future<void> run() async {
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      do {
        _again = false;
        await _once();
      } while (_again);
    } finally {
      _running = false;
    }
  }

  Future<void> _once() async {
    final synced = <String, List<int>>{};
    final raw = load();
    if (raw is String) {
      try {
        final json = jsonDecode(raw);
        if (json is Map) {
          for (final MapEntry(:key, :value) in json.entries) {
            if (key is String && value is List) {
              synced[key] = [...value.whereType<int>()];
            }
          }
        }
      } on FormatException {
        // Sent again in full.
      }
    }
    final now = read();
    for (final MapEntry(key: id, value: p) in now.entries) {
      final days = p.done.toList()..sort();
      if (listEquals(synced[id], days)) continue;
      try {
        await put(id, days, p.started);
        synced[id] = days;
      } catch (error) {
        debugPrint('[friends] plan $id sync failed: $error');
      }
    }
    for (final id in [...synced.keys]) {
      if (now.containsKey(id)) continue;
      try {
        await delete(id);
        synced.remove(id);
      } catch (error) {
        debugPrint('[friends] leaving plan $id failed: $error');
      }
    }
    store(jsonEncode(synced));
  }
}

// ── Contacts ────────────────────────────────────────────────────────────────

/// The phone's contacts. A provider so tests can stand in for the platform.
final deviceContactsProvider = Provider<DeviceContacts>(
  (ref) => const DeviceContacts(),
);

/// The calling code for numbers saved without one: the country of the
/// member's branch, else the phone's region, else the UK's.
final defaultDialCodeProvider = Provider<String>((ref) {
  final venues = ref.watch(currentCampusProvider)?.venues ?? const [];
  for (final venue in venues) {
    if (dialCodeFor(venue.country) case final code?) return code;
  }
  return dialCodeFor(PlatformDispatcher.instance.locale.countryCode) ?? '44';
});

/// What "From your contacts" shows.
@immutable
class ContactFriendsState {
  const ContactFriendsState({
    required this.access,
    this.matches = const [],
    this.syncing = false,
  });

  final ContactsAccess access;

  /// Members among the contacts, or with many of the same contacts.
  final List<FriendCandidate> matches;
  final bool syncing;

  ContactFriendsState copyWith({
    ContactsAccess? access,
    List<FriendCandidate>? matches,
    bool? syncing,
  }) => ContactFriendsState(
    access: access ?? this.access,
    matches: matches ?? this.matches,
    syncing: syncing ?? this.syncing,
  );
}

/// Friends from the phone's contacts. Nothing is read until the member taps
/// "Find friends from contacts" and allows access; after that the contacts
/// are sent again at most once a week while access stays on. Turning access
/// off in Settings makes the server forget them.
final contactFriendsProvider =
    AsyncNotifierProvider<ContactFriendsNotifier, ContactFriendsState>(
      ContactFriendsNotifier.new,
    );

class ContactFriendsNotifier extends AsyncNotifier<ContactFriendsState> {
  static const _syncedKey = 'friends_contacts_synced_at';
  static const _resync = Duration(days: 7);

  @override
  Future<ContactFriendsState> build() async {
    final mode = ref.watch(friendsModeProvider);
    if (mode == FriendsMode.off || mode == FriendsMode.signedOut) {
      return const ContactFriendsState(access: ContactsAccess.notAsked);
    }
    final cache = ref.watch(cacheServiceProvider);
    final access = await ref.watch(deviceContactsProvider).access();
    final syncedAt = DateTime.tryParse(
      '${cache.getPreference<Object?>(_syncedKey, '')}',
    );
    if (access != ContactsAccess.granted) {
      // Access was taken away: the server forgets the contacts too.
      if (syncedAt != null) {
        cache.cachePreference(_syncedKey, null);
        unawaited(
          ref.read(friendDiscoveryProvider).forgetContacts().catchError((_) {}),
        );
      }
      return ContactFriendsState(access: access);
    }
    if (syncedAt == null || DateTime.now().difference(syncedAt) > _resync) {
      return ContactFriendsState(access: access, matches: await _sync());
    }
    final matches = await ref.read(friendDiscoveryProvider).contactMatches();
    return ContactFriendsState(access: access, matches: matches);
  }

  /// Asks for access (the system's prompt) and, once allowed, finds who is
  /// on Kharis. Blocked for good opens the phone's Settings instead.
  Future<void> connect() async {
    final device = ref.read(deviceContactsProvider);
    final current =
        state.valueOrNull ??
        const ContactFriendsState(access: ContactsAccess.notAsked);
    if (current.access == ContactsAccess.blocked) {
      await device.openSettings();
      return;
    }
    final access = await device.request();
    if (access != ContactsAccess.granted) {
      state = AsyncData(current.copyWith(access: access));
      return;
    }
    state = AsyncData(current.copyWith(access: access, syncing: true));
    try {
      state = AsyncData(
        ContactFriendsState(access: access, matches: await _sync()),
      );
    } catch (error, stack) {
      state = AsyncError(error, stack);
    }
  }

  /// Sends [id] a request from "From your contacts".
  Future<void> add(String id) async {
    _set(id, PersonRelation.outgoing);
    try {
      final result = await ref.read(friendsRepositoryProvider).requestUser(id);
      if (result == AddFriendResult.accepted) _set(id, PersonRelation.friend);
    } catch (_) {
      _set(id, PersonRelation.none);
      rethrow;
    }
  }

  Future<List<FriendCandidate>> _sync() async {
    final details = await ref.read(deviceContactsProvider).read();
    final dial = ref.read(defaultDialCodeProvider);
    final phones = {
      for (final raw in details.phones) ?toE164(raw, dialCode: dial),
    }.toList();
    final emails = {
      for (final raw in details.emails)
        if (raw.trim().contains('@')) raw.trim().toLowerCase(),
    }.toList();
    final matches = await ref
        .read(friendDiscoveryProvider)
        .syncContacts(phones: phones, emails: emails);
    ref
        .read(cacheServiceProvider)
        .cachePreference(_syncedKey, DateTime.now().toIso8601String());
    return matches;
  }

  void _set(String id, PersonRelation relation) {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(
        matches: [
          for (final c in current.matches)
            c.id == id ? c.copyWith(relation: relation) : c,
        ],
      ),
    );
  }
}
