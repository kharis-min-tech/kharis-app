import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/core/services/notification_service.dart';
import 'package:kharis_app/features/player/data/audio_player_service.dart';
import 'package:kharis_app/features/player/data/related_messages.dart';
import 'package:kharis_app/features/player/presentation/screens/media_player_screen.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/ui/components/k_rising_route.dart';

export 'package:kharis_app/features/player/presentation/media_mode.dart';

/// Opens the unified player for [sermon] and starts the right engine.
///
/// Every list that plays a message goes through here, so every tap lands on
/// the same [MediaPlayerScreen]:
/// - audio (with or without a video option): the audio load kicks off first,
///   then the screen opens in audio mode and attaches to that load;
/// - video (requested via [mode], or the only medium): the screen opens
///   straight in video mode and the sermon never reaches
///   [AudioPlayerService.play];
/// - no media at all: no screen; the failure snackbar explains.
///
/// [queue] is a list the member chose to play from (a collection, a theme, a
/// Bible book), named by [title]: the rest of it plays next. Null, for a
/// message found in the library or in search, plays the rest of its series
/// instead, if it has one. What the member queued themselves is kept, and
/// plays first either way. Re-tapping the message already playing just opens
/// the player and resumes, without reloading.
///
/// The returned future completes when the audio load settles (immediately for
/// video), never waiting for playback itself to end.
Future<void> startPlayback(
  BuildContext context,
  WidgetRef ref,
  Sermon sermon, {
  List<Sermon>? queue,
  String? title,
  MediaMode? mode,
  Duration? audioStartAt,
}) {
  // Reentry latch: a double-tap fires a second call before the incoming route
  // covers the row. Without this, each tap stacks another MediaPlayerScreen —
  // and in video mode each stacked screen autoplays its own YouTube engine.
  // Popping the player clears the latch via [Route.isActive].
  final active = _playerRoute;
  if (active != null && active.isActive) return Future.value();

  // Root navigator: the player overlays the tab shell, like the /player route.
  final navigator = Navigator.of(context, rootNavigator: true);
  final items = queue ?? seriesQueue(ref, sermon);
  final name = queue == null ? sermon.series?.trim() : title;

  if (resolveInitialMode(sermon, mode) == MediaMode.video) {
    _pushPlayer(navigator, sermon, MediaMode.video, items, name);
    return Future.value();
  }

  final started = _start(
    ref.read(audioPlayerServiceProvider),
    sermon,
    queue: items,
    title: name,
    startAt: audioStartAt,
  );
  if (sermon.hasAudio) {
    _pushPlayer(navigator, sermon, MediaMode.audio, items, name);
  }
  return started;
}

/// [sermon]'s series in preaching order, so its later parts play next and
/// Previous reaches the earlier ones. Just [sermon] when it has none, or
/// while the library is loading.
List<Sermon> seriesQueue(WidgetRef ref, Sermon sermon) {
  final parts = seriesOf(
    sermon,
    ref.read(sermonsProvider).valueOrNull ?? const <Sermon>[],
  );
  return parts.any((s) => s.id == sermon.id) ? parts : [sermon];
}

/// The player route currently on the navigator, if any. See [startPlayback].
Route<void>? _playerRoute;

void _pushPlayer(
  NavigatorState navigator,
  Sermon sermon,
  MediaMode mode,
  List<Sermon> queue,
  String? title,
) {
  // Rises over where the member was, and drags down to close.
  final route = KRisingRoute<void>(
    builder: (_) => MediaPlayerScreen(
      sermon: sermon,
      mode: mode,
      queue: queue,
      queueTitle: title,
    ),
  );
  _playerRoute = route;
  unawaited(navigator.push(route));
}

/// Starts audio playback of [sermon] without touching navigation, and tells
/// the member when it fails. Used by [startPlayback] and by the player screen
/// when the member toggles from video back to audio or skips in video mode.
///
/// [startAt] wins over the saved resume point (engine handoffs, note
/// anchors); [queue], [title] and [yours] are as in
/// [AudioPlayerService.play].
Future<void> startAudioPlayback(
  WidgetRef ref,
  Sermon sermon, {
  Duration? startAt,
  List<Sermon>? queue,
  String? title,
  Set<String> yours = const {},
}) => _start(
  ref.read(audioPlayerServiceProvider),
  sermon,
  startAt: startAt,
  queue: queue,
  title: title,
  yours: yours,
);

/// Holds the service rather than the [WidgetRef] so a retry still works after
/// the list that started playback has been scrolled away or unmounted. The
/// service is root-scoped, so it outlives every screen.
///
/// Uses [kharisMessengerKey] for the same reason: no [BuildContext] is
/// captured.
Future<void> _start(
  AudioPlayerService service,
  Sermon sermon, {
  Duration? startAt,
  List<Sermon>? queue,
  String? title,
  Set<String> yours = const {},
}) async {
  if (await service.play(
    sermon,
    startAt: startAt,
    queue: queue,
    title: title,
    yours: yours,
  )) {
    return;
  }
  _tellFailure(service, sermon);
}

/// Tries again in the same queue, and says so if that fails too.
Future<void> _retry(AudioPlayerService service, Sermon sermon) async {
  if (await service.retry()) return;
  _tellFailure(service, sermon);
}

void _tellFailure(AudioPlayerService service, Sermon sermon) {
  final failure = service.failure;
  // No failure recorded, or it belongs to a newer request: that request owns
  // the message the member is actually waiting on.
  if (failure == null || failure.sermonId != sermon.id) return;

  kharisMessengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(failure.message),
        duration: const Duration(seconds: 6),
        action: sermon.hasAudio
            ? SnackBarAction(
                label: 'Retry',
                onPressed: () => unawaited(_retry(service, sermon)),
              )
            : null,
      ),
    );
}
