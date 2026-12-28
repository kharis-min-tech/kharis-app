import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/features/home/data/daily_content_repository.dart'
    show readingDateKey;
import 'package:kharis_app/features/home/data/streak_repository.dart';
import 'package:kharis_app/features/notes/data/note_timeline_key.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/network/api_error.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/shared/providers/streaks_provider.dart';

import '../data/nudges.dart';
import '../data/sample_friends.dart' show kSampleProgress;
import 'friends_providers.dart';
import 'friends_sync.dart';

final nudgesApiProvider = Provider<NudgesApi>((ref) => NudgesApi());

/// What nudges and their replies can say: the API's list, or the built-in
/// one until it arrives (and while Friends is not live).
final nudgeOptionsProvider =
    FutureProvider<({List<NudgePreset> presets, List<NudgeReply> replies})>((
      ref,
    ) async {
      const fallback = (presets: kNudgePresets, replies: kNudgeReplies);
      if (ref.watch(friendsModeProvider) != FriendsMode.live) return fallback;
      try {
        final data = NudgesApi.data(
          await ref.watch(nudgesApiProvider).presets(),
        );
        if (data is! Map) return fallback;
        final presets = [
          for (final p in (data['presets'] as List? ?? const []))
            if (p case {'id': final String id, 'text': final String text})
              NudgePreset(id, NudgeKind.parse(p['kind']), text),
        ];
        final replies = [
          for (final r in (data['replies'] as List? ?? const []))
            if (r case {'id': final String id, 'text': final String text})
              NudgeReply(id, text),
        ];
        return (
          presets: presets.isEmpty ? kNudgePresets : presets,
          replies: replies.isEmpty ? kNudgeReplies : replies,
        );
      } catch (_) {
        return fallback;
      }
    });

/// How each friend's day is going, for those who can be nudged (they share
/// their progress and allow nudges). From the API when live; sample days
/// for the sample friends in debug builds; empty otherwise, so no nudge
/// button shows.
final friendProgressProvider =
    AsyncNotifierProvider<FriendProgressNotifier, Map<String, FriendProgress>>(
      FriendProgressNotifier.new,
    );

class FriendProgressNotifier
    extends AsyncNotifier<Map<String, FriendProgress>> {
  @override
  Future<Map<String, FriendProgress>> build() async {
    final mode = ref.watch(friendsModeProvider);
    if (mode == FriendsMode.sample) {
      return {
        for (final p in kSampleProgress)
          if (ref.watch(friendByIdProvider(p.friendId))?.isFriend == true)
            p.friendId: p,
      };
    }
    if (mode != FriendsMode.live) return const {};
    final data = NudgesApi.data(await ref.watch(nudgesApiProvider).progress());
    return {
      for (final p in [
        for (final raw in (data as List? ?? const []))
          ?FriendProgress.fromApi(raw),
      ])
        p.friendId: p,
    };
  }

  /// Nudges [friendId] with [preset]. After it, they cannot be nudged again
  /// today. Throws the API's refusal (they already had one today, already
  /// did it, or do not take nudges).
  Future<void> nudge(String friendId, String preset) async {
    // Sample friends are not real: nothing is sent.
    if (ref.read(friendsModeProvider) != FriendsMode.sample) {
      await ref
          .read(nudgesApiProvider)
          .send(friendId: friendId, preset: preset);
    }
    final current = state.valueOrNull ?? const {};
    final progress = current[friendId];
    if (progress == null) return;
    state = AsyncData({
      ...current,
      friendId: progress.copyWith(canNudge: false, nudgedByMe: true),
    });
  }
}

/// Friends whose nudges the member muted. They are never told: their
/// nudges look sent to them and simply never arrive. From the API when
/// live; kept on this phone for sample friends.
final nudgeMutesProvider =
    AsyncNotifierProvider<NudgeMutesNotifier, Set<String>>(
      NudgeMutesNotifier.new,
    );

class NudgeMutesNotifier extends AsyncNotifier<Set<String>> {
  static const _sampleKey = 'nudge_mutes_sample';

  @override
  Future<Set<String>> build() async {
    final mode = ref.watch(friendsModeProvider);
    if (mode == FriendsMode.live) {
      final data = NudgesApi.data(await ref.watch(nudgesApiProvider).mutes());
      return {
        ...?(data is Map ? data['userIds'] as List? : null)
            ?.whereType<String>(),
      };
    }
    if (mode == FriendsMode.sample) {
      final saved = ref
          .watch(cacheServiceProvider)
          .getPreference<Object?>(_sampleKey, null);
      return {...?(saved is List ? saved.whereType<String>() : null)};
    }
    return const {};
  }

  /// Mutes or unmutes [friendId]'s nudges. Shows at once; put back if the
  /// API refuses.
  Future<void> setMuted(String friendId, {required bool muted}) async {
    final before = state.valueOrNull ?? const <String>{};
    final next = {...before};
    muted ? next.add(friendId) : next.remove(friendId);
    state = AsyncData(next);
    if (ref.read(friendsModeProvider) == FriendsMode.sample) {
      ref
          .read(cacheServiceProvider)
          .cachePreference(_sampleKey, next.toList()..sort());
      return;
    }
    try {
      final api = ref.read(nudgesApiProvider);
      await (muted ? api.mute(friendId) : api.unmute(friendId));
    } catch (_) {
      state = AsyncData(before);
      rethrow;
    }
  }
}

/// Sends a one-tap reply to nudge [nudgeId]. The friend sees it in their
/// inbox, not as a phone notification.
final nudgeReplierProvider =
    Provider<Future<void> Function(String nudgeId, String reply)>((ref) {
      return (nudgeId, reply) =>
          ref.read(nudgesApiProvider).reply(nudgeId, reply);
    });

// ── Telling the API what the member did today ───────────────────────────────

/// Counts listening to the latest message today. Fed every saved playback
/// position (see `PlaybackHistory.onHeard`); [reached] fires once a day, when
/// the latest message has had [StreakRepository.listeningThreshold] of it.
class LatestListenTracker {
  LatestListenTracker({required this.latest, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  /// The newest message, or null while the library loads.
  final Sermon? Function() latest;
  final DateTime Function() _clock;

  final ValueNotifier<String?> reached = ValueNotifier(null);

  String? _day;
  Duration _heard = Duration.zero;

  void record(Sermon sermon, Duration previous, Duration position) {
    final newest = latest();
    if (newest == null) return;
    if (NoteTimelineKey.of(sermon).canonical !=
        NoteTimelineKey.of(newest).canonical) {
      return;
    }
    final step = position - previous;
    if (step <= Duration.zero || step > StreakRepository.maxListeningStep) {
      return;
    }
    final today = readingDateKey(_clock());
    if (today != _day) {
      _day = today;
      _heard = Duration.zero;
    }
    final before = _heard;
    _heard += step;
    final threshold = StreakRepository.listeningThreshold;
    if (before < threshold && _heard >= threshold) reached.value = today;
  }
}

final latestListenTrackerProvider = Provider<LatestListenTracker>((ref) {
  final tracker = LatestListenTracker(
    // Only while Friends is live, and only from a library already loaded:
    // saving a playback position must never start loading it.
    latest: () =>
        ref.read(friendsModeProvider) == FriendsMode.live &&
            ref.exists(sermonsProvider)
        ? ref.read(latestSermonsProvider).firstOrNull
        : null,
  );
  ref.onDispose(tracker.reached.dispose);
  return tracker;
});

/// While Friends is live: tells the API when today's reading is marked read
/// and when the latest message has been listened to, once a day each, so
/// friends see it and are not offered a nudge for it. Watched by the app
/// root.
final nudgeActivityProvider = Provider<void>((ref) {
  if (ref.watch(friendsModeProvider) != FriendsMode.live) return;
  final member = ref.watch(friendsMemberIdProvider);
  if (member == null) return;
  final api = ref.watch(nudgesApiProvider);
  final cache = ref.watch(cacheServiceProvider);

  Future<void> report({bool read = false, bool listened = false}) async {
    final today = readingDateKey(DateTime.now());
    final key = 'nudge_reported.$member.${read ? 'read' : 'listened'}';
    if (cache.getPreference<Object?>(key, null) == today) return;
    try {
      await api.recordToday(
        localDate: today,
        timeZone: await ref.read(deviceTimeZoneProvider.future),
        read: read ? true : null,
        listened: listened ? true : null,
      );
      cache.cachePreference(key, today);
    } catch (error) {
      debugPrint(
        '[nudges] reporting today failed: ${ApiError.statusOf(error)}',
      );
    }
  }

  ref.listen<bool>(readTodayProvider, (_, read) {
    if (read) unawaited(report(read: true));
  }, fireImmediately: true);

  final tracker = ref.watch(latestListenTrackerProvider);
  void heard() {
    if (tracker.reached.value != null) unawaited(report(listened: true));
  }

  tracker.reached.addListener(heard);
  ref.onDispose(() => tracker.reached.removeListener(heard));
});
