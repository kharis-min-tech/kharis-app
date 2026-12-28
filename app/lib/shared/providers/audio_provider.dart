import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:kharis_app/features/friends/providers/nudges_providers.dart'
    show latestListenTrackerProvider;

import '../models/sermon.dart';
import '../../features/player/data/audio_player_service.dart';
import '../../features/player/data/kharis_audio_handler.dart';
import '../../features/player/data/playback_history.dart';
import '../../features/player/data/related_messages.dart';
import '../../features/player/data/sleep_timer.dart';
import 'cache_provider.dart';
import 'downloads_provider.dart';
import 'sermon_provider.dart';
import 'streaks_provider.dart';

/// Resume points, recently played and sermon snapshots, shared by the audio
/// and video engines. Every position either engine saves also feeds the
/// messages streak.
final playbackHistoryProvider = Provider<PlaybackHistory>((ref) {
  return PlaybackHistory(
    ref.watch(cacheServiceProvider),
    onListened: ref.watch(streakRepositoryProvider).recordListening,
    onHeard: ref.watch(latestListenTrackerProvider).record,
  );
});

/// Where the member is with one message (not started, "28 min left", or
/// finished), redrawn whenever the history records a new position.
final listeningProgressProvider = Provider.autoDispose
    .family<ListeningProgress, Sermon>((ref, sermon) {
      final history = ref.watch(playbackHistoryProvider);
      void changed() => ref.invalidateSelf();
      history.changes.addListener(changed);
      ref.onDispose(() => history.changes.removeListener(changed));
      return history.progressOf(sermon);
    });

/// The OS media controls (notification, lock screen, CarPlay). `main`
/// overrides this with the one instance `AudioService.init` created; null
/// (tests, hosts without the platform) runs the engine without them.
final audioHandlerProvider = Provider<KharisAudioHandler?>((ref) => null);

/// Singleton [AudioPlayerService] scoped to the widget tree root, bound to
/// the OS media controls. Disposed automatically when the provider scope is
/// destroyed.
final audioPlayerServiceProvider = Provider<AudioPlayerService>((ref) {
  final cache = ref.read(cacheServiceProvider);
  final service = AudioPlayerService(
    cache,
    history: ref.read(playbackHistoryProvider),
    localAudio: ref.read(downloadsRepositoryProvider).localAudioUri,
    pickNext: (queue, declined) {
      final history = ref.read(playbackHistoryProvider);
      final queued = {for (final s in queue.items) s.id};
      return relatedMessages(
        queue.items.last,
        ref.read(sermonsProvider).valueOrNull ?? const [],
        limit: 1,
        skip: (s) =>
            !s.hasAudio ||
            queued.contains(s.id) ||
            declined.contains(s.id) ||
            history.progressOf(s) is Finished,
      ).firstOrNull;
    },
  );
  // The mini player comes back before the library has loaded.
  ref.listen(sermonsProvider, (_, next) {
    if (next.hasValue) unawaited(service.refreshPick());
  });
  final handler = ref.read(audioHandlerProvider);
  handler?.attach(service);
  ref.onDispose(() {
    handler?.detach(service);
    service.dispose();
  });
  return service;
});

/// The player's sleep timer, over the one audio engine.
final sleepTimerProvider = Provider<SleepTimer>((ref) {
  final timer = SleepTimer(ref.watch(audioPlayerServiceProvider));
  ref.onDispose(() => unawaited(timer.dispose()));
  return timer;
});

/// Currently loaded [Sermon], or null when nothing is queued.
///
/// Note: this is a plain [Provider] — it reflects the snapshot at read time.
/// For reactive UI updates, combine with [playerStateProvider] which fires
/// on every state transition and forces dependent widgets to re-evaluate.
final currentSermonProvider = Provider<Sermon?>((ref) {
  // Re-read on every playerState change so widgets stay in sync.
  ref.watch(playerStateProvider);
  return ref.read(audioPlayerServiceProvider).currentSermon;
});

/// Emits [PlayerState] on every just_audio playback transition.
final playerStateProvider = StreamProvider<PlayerState>((ref) {
  return ref.watch(audioPlayerServiceProvider).playerStateStream;
});

/// Emits the current playback position, updated ~200 ms by just_audio.
final positionProvider = StreamProvider<Duration>((ref) {
  return ref.watch(audioPlayerServiceProvider).positionStream;
});

/// Emits the total duration of the loaded source; null until known.
final durationProvider = StreamProvider<Duration?>((ref) {
  return ref.watch(audioPlayerServiceProvider).durationStream;
});

/// The load failure the member still needs to see, or null when playback is
/// healthy.
///
/// Seeded with the service's current failure so a widget that mounts *after*
/// the failure — the full player opened from the mini player, say — still
/// renders the error and its retry.
final playbackFailureProvider = StreamProvider<PlaybackFailure?>((ref) async* {
  final service = ref.watch(audioPlayerServiceProvider);
  yield service.failure;
  yield* service.failureStream;
});

/// The queue the audio engine is playing from; null when nothing is loaded.
final playbackQueueProvider = StreamProvider<PlaybackQueue?>((ref) async* {
  final service = ref.watch(audioPlayerServiceProvider);
  yield service.queue;
  yield* service.queueStream;
});

/// The persisted playback rate.
final playbackSpeedProvider = StreamProvider<double>((ref) async* {
  final service = ref.watch(audioPlayerServiceProvider);
  yield service.speed;
  yield* service.speedStream;
});

/// Whether a related message plays once the queue runs out.
final autoplayProvider = StreamProvider<bool>((ref) async* {
  final service = ref.watch(audioPlayerServiceProvider);
  yield service.autoplay;
  yield* service.autoplayStream;
});

/// Whether the current message repeats when it ends.
final repeatOneProvider = StreamProvider<bool>((ref) async* {
  final service = ref.watch(audioPlayerServiceProvider);
  yield service.repeatOne;
  yield* service.repeatOneStream;
});
