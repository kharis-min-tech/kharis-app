import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import 'package:kharis_app/features/player/data/playback_queue.dart';
import 'package:kharis_app/features/player/data/time_skip.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

/// A snapshot of whichever engine currently owns playback, so [PlayerControls]
/// can drive audio (just_audio) and video (YouTube) with one control row.
///
/// Null on [PlayerControls.transport] means the audio service, read reactively
/// from the Riverpod providers. A video host supplies a binding rebuilt from
/// its own streams instead.
@immutable
class TransportBinding {
  const TransportBinding({
    required this.isPlaying,
    required this.isBuffering,
    required this.speed,
    required this.repeatOn,
    required this.onPlay,
    required this.onPause,
    required this.onSetSpeed,
    required this.onToggleRepeat,
    this.onPrevious,
    this.onNext,
    this.onSeekBy,
  });

  final bool isPlaying;
  final bool isBuffering;
  final double speed;
  final bool repeatOn;

  /// Null disables Play / Pause (the engine cannot act on it yet).
  final VoidCallback? onPlay;
  final VoidCallback? onPause;
  final ValueChanged<double> onSetSpeed;
  final VoidCallback onToggleRepeat;

  /// Null disables the control (first message, already at its start).
  final VoidCallback? onPrevious;

  /// Null disables the control (last message in the queue).
  final VoidCallback? onNext;

  /// Moves playback by a signed offset (15 s either way), clamped
  /// to the message. Null disables both skip buttons.
  final ValueChanged<Duration>? onSeekBy;
}

/// Transport controls: one row with the round Play (80 across) in the middle
/// and the time skips (60) either side of it: circular arrows with 15 in
/// them, apart from Previous and Next (a triangle against a bar).
///
/// Listening: speed | back 15 s | play/pause | forward 15 s | Repeat.
/// With [simple], during setup, only the middle three.
/// Previous and Next live in the queue sheet, which also shows what they
/// lead to. The speed chip cycles 1× → 1.25× → 1.5× → 2× → 0.75× and
/// persists. Repeat loops the current message. The sleep timer is in the row
/// of actions under these ([PlayerActions]).
///
/// Watching (a [transport] is given): previous | back 15 s | play/pause |
/// forward 15 s | next, with speed and Repeat below, since video has no
/// queue sheet. Previous and Next walk the list the member launched from,
/// Spotify-style: Previous restarts the message once it is past three
/// seconds, otherwise steps back; both disable at the ends.
///
/// Play/pause dims when disabled and shows a spinner while buffering.
class PlayerControls extends ConsumerWidget {
  const PlayerControls({
    super.key,
    this.transport,
    this.onRestart,
    this.simple = false,
  });

  /// Play and the time skips alone.
  final bool simple;

  /// The engine these controls operate. Null drives the audio service.
  final TransportBinding? transport;

  /// Starts the message on screen again when the audio service no longer
  /// holds it (the phone closed it while this screen stayed open). Without
  /// it Play would have nothing to resume.
  final VoidCallback? onRestart;

  static const List<double> speeds = [1, 1.25, 1.5, 2, 0.75];

  /// Play's diameter in the player (the approved redesign).
  static const double playSize = 80;

  /// The time skips' size either side of Play.
  static const double skipSize = 60;

  /// Narrower than this (a small phone, large text), Play and the skips take
  /// their standard sizes (56 and 44) instead.
  static const double compactWidth = 340;

  /// The speed after [current] in [speeds]; unknown rates restart the cycle.
  static double nextSpeed(double current) {
    final index = speeds.indexWhere((s) => (s - current).abs() < 0.01);
    return speeds[(index + 1) % speeds.length];
  }

  static String _speedLabel(double speed) {
    final s = speed == speed.roundToDouble()
        ? speed.toStringAsFixed(0)
        : speed.toString();
    return '$s×';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final binding = transport ?? _audioBinding(ref);
    final listening = transport == null;

    final seekBy = binding.onSeekBy;
    final speed = _speedLabel(binding.speed);
    void cycleSpeed() => binding.onSetSpeed(nextSpeed(binding.speed));
    // The chip is 40 tall; the area round it takes taps too, so the target
    // is the full 44.
    final speedChip = Semantics(
      button: true,
      label: 'Playback speed $speed',
      onTap: cycleSpeed,
      excludeSemantics: true,
      child: GestureDetector(
        key: const Key('player-speed'),
        behavior: HitTestBehavior.opaque,
        onTap: cycleSpeed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: KSize.touchMin,
            minHeight: KSize.touchMin,
          ),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: KChip(label: speed, onTap: cycleSpeed),
          ),
        ),
      ),
    );
    final repeat = Semantics(
      button: true,
      toggled: binding.repeatOn,
      label: 'Repeat this message',
      onTap: binding.onToggleRepeat,
      excludeSemantics: true,
      child: KIconButton(
        key: const Key('player-repeat'),
        icon: KIcons.repeat,
        label: 'Repeat this message',
        variant: binding.repeatOn
            ? KIconButtonVariant.filled
            : KIconButtonVariant.plain,
        color: binding.repeatOn ? context.k.primaryText : null,
        onPressed: binding.onToggleRepeat,
      ),
    );

    Widget transportRow(bool compact) => Row(
      mainAxisAlignment: simple
          ? MainAxisAlignment.spaceEvenly
          : MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (simple)
          const SizedBox.shrink()
        else if (listening)
          speedChip
        else
          KIconButton(
            key: const Key('player-previous'),
            icon: KIcons.previousMessage,
            label: 'Previous message',
            variant: KIconButtonVariant.filled,
            onPressed: binding.onPrevious,
          ),
        KSkipButton(
          key: const Key('skip-back'),
          iconSize: compact ? 28 : 34,
          label: 'Back ${TimeSkip.back.inSeconds} seconds',
          size: compact ? KSize.touchMin : skipSize,
          onPressed: seekBy == null ? null : () => seekBy(-TimeSkip.back),
        ),
        KPlayButton(
          key: const ValueKey('player-play-pause'),
          playing: binding.isPlaying,
          loading: binding.isBuffering,
          size: compact ? KSize.cta : playSize,
          onPressed: binding.isPlaying ? binding.onPause : binding.onPlay,
        ),
        KSkipButton(
          key: const Key('skip-forward'),
          forward: true,
          iconSize: compact ? 28 : 34,
          label: 'Forward ${TimeSkip.forward.inSeconds} seconds',
          size: compact ? KSize.touchMin : skipSize,
          onPressed: seekBy == null ? null : () => seekBy(TimeSkip.forward),
        ),
        if (simple)
          const SizedBox.shrink()
        else if (listening)
          repeat
        else
          KIconButton(
            key: const Key('player-next'),
            icon: KIcons.nextMessage,
            label: 'Next message',
            variant: KIconButtonVariant.filled,
            onPressed: binding.onNext,
          ),
      ],
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < compactWidth;
            // Huge text on a small phone can outgrow even the compact row:
            // shrink it to fit rather than overflow.
            return FittedBox(
              fit: BoxFit.scaleDown,
              // At least the full width (so spaceBetween spreads the row),
              // more when the controls need it.
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: constraints.maxWidth),
                child: IntrinsicWidth(child: transportRow(compact)),
              ),
            );
          },
        ),
        if (!listening) ...[
          const SizedBox(height: KSpace.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [speedChip, repeat],
          ),
        ],
      ],
    );
  }

  TransportBinding _audioBinding(WidgetRef ref) {
    final service = ref.read(audioPlayerServiceProvider);
    final playerState = ref.watch(playerStateProvider).valueOrNull;
    final processingState = playerState?.processingState;
    // A finished message is not "playing", whatever the engine's flag says:
    // the button must offer Play, and Play restarts it. Neither is an idle
    // engine: a fatal Android error idles ExoPlayer while the flag stays
    // set, and Pause over a stopped player does nothing.
    final isPlaying =
        (playerState?.playing ?? false) &&
        processingState != ProcessingState.completed &&
        processingState != ProcessingState.idle;
    final queue = ref.watch(playbackQueueProvider).valueOrNull;
    final position = ref.watch(positionProvider).valueOrNull ?? Duration.zero;
    final repeatOn = ref.watch(repeatOneProvider).valueOrNull ?? false;
    final skips = queueSkips(
      queue: queue,
      position: position,
      onRestart: () => unawaited(service.skipToPrevious()),
      onPrevious: () => unawaited(service.skipToPrevious()),
      onNext: () => unawaited(service.skipToNext()),
    );

    return TransportBinding(
      isPlaying: isPlaying,
      isBuffering:
          processingState == ProcessingState.loading ||
          processingState == ProcessingState.buffering,
      speed: ref.watch(playbackSpeedProvider).valueOrNull ?? 1.0,
      repeatOn: repeatOn,
      onPlay: () => service.currentSermon == null && onRestart != null
          ? onRestart!()
          : unawaited(service.resume()),
      onPause: () => unawaited(service.pause()),
      onSetSpeed: (speed) => unawaited(service.setSpeed(speed)),
      onToggleRepeat: () => unawaited(service.setRepeatOne(!repeatOn)),
      onPrevious: skips.previous,
      onNext: skips.next,
      onSeekBy: (offset) => unawaited(service.seekBy(offset)),
    );
  }
}

/// Previous / Next callbacks for [queue] at [position], or null where the
/// control is disabled. Both engines use this so audio and video follow the
/// same rules ([PlaybackQueue.previousAction]).
({VoidCallback? previous, VoidCallback? next}) queueSkips({
  required PlaybackQueue? queue,
  required Duration position,
  required VoidCallback onRestart,
  required VoidCallback onPrevious,
  required VoidCallback onNext,
}) {
  if (queue == null) return (previous: null, next: null);
  final VoidCallback? previous = switch (queue.previousAction(position)) {
    PreviousAction.restart => onRestart,
    PreviousAction.previousItem => onPrevious,
    PreviousAction.none => null,
  };
  return (previous: previous, next: queue.hasNext ? onNext : null);
}
