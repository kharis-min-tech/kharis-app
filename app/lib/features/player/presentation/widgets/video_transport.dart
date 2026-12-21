import 'dart:async';

import 'package:flutter/material.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import 'package:kharis_app/features/player/data/playback_queue.dart';
import 'package:kharis_app/features/player/data/time_skip.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_controls.dart';
import 'package:kharis_app/features/player/presentation/widgets/seek_bar.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/ui/components/components.dart';

/// Whether the big button shows the spinner for a video in [state]: while
/// it buffers, and while the embed is still loading before its first frame.
/// Watch takes a few seconds to load YouTube, and a Play button there read
/// as paused. An embed that never starts gets the engine's "taking too long"
/// banner after its start timeout, so this never spins for good.
bool videoLoading(PlayerState state) => switch (state) {
  PlayerState.buffering || PlayerState.unknown || PlayerState.unStarted => true,
  PlayerState.playing ||
  PlayerState.paused ||
  PlayerState.ended ||
  PlayerState.cued => false,
};

/// Seek bar + transport row bound to the YouTube engine.
///
/// Position comes from the controller's own [YoutubePlayerController
/// .videoStateStream] — the package's existing update channel, mirroring how
/// audio leans on just_audio's streams; no polling timer is added.
class VideoTransport extends StatelessWidget {
  const VideoTransport({
    super.key,
    required this.controller,
    required this.queue,
    required this.speed,
    required this.repeatOn,
    required this.pins,
    this.friendNotes = const [],
    required this.onSetSpeed,
    required this.onToggleRepeat,
    required this.onRestart,
    required this.onOpen,
  });

  final YoutubePlayerController controller;
  final PlaybackQueue queue;
  final double speed;
  final bool repeatOn;

  /// Note pins, already on the video timeline.
  final List<Duration> pins;

  /// Friends' notes on the message, already on the video timeline.
  final List<SeekBarFriendNote> friendNotes;
  final ValueChanged<double> onSetSpeed;
  final VoidCallback onToggleRepeat;
  final VoidCallback onRestart;
  final ValueChanged<Sermon> onOpen;

  void _seek(Duration target) {
    unawaited(
      controller.seekTo(
        seconds: target.inMilliseconds / 1000,
        allowSeekAhead: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<YoutubePlayerValue>(
      stream: controller.stream,
      initialData: controller.value,
      builder: (context, valueSnapshot) {
        final value = valueSnapshot.data ?? controller.value;
        final state = value.playerState;
        final duration = value.metaData.duration;

        return StreamBuilder<YoutubeVideoState>(
          stream: controller.videoStateStream,
          builder: (context, stateSnapshot) {
            final position = stateSnapshot.data?.position ?? Duration.zero;
            final skips = queueSkips(
              queue: queue,
              position: position,
              onRestart: onRestart,
              onPrevious: () => onOpen(queue.previous!),
              onNext: () => onOpen(queue.next!),
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SeekBar(
                  position: position,
                  duration: duration,
                  onSeek: _seek,
                  pins: pins,
                  friendNotes: friendNotes,
                  seed:
                      queue.items.elementAtOrNull(queue.index)?.id.hashCode ??
                      0,
                ),
                const SizedBox(height: KSpace.x3),
                PlayerControls(
                  transport: TransportBinding(
                    isPlaying: state == PlayerState.playing,
                    isBuffering: videoLoading(state),
                    speed: speed,
                    repeatOn: repeatOn,
                    onPlay: controller.playVideo,
                    onPause: controller.pauseVideo,
                    onSetSpeed: onSetSpeed,
                    onToggleRepeat: onToggleRepeat,
                    onPrevious: skips.previous,
                    onNext: skips.next,
                    onSeekBy: (offset) =>
                        _seek(TimeSkip.target(position, offset, duration)),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
