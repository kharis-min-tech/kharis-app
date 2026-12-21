import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import 'package:kharis_app/features/player/presentation/widgets/youtube_web_embed.dart';
import 'package:kharis_app/ui/components/components.dart';

/// The video picture at 16:9 with rounded corners: the YouTube engine on
/// devices, a plain iframe embed on the web, or a blank frame when there is
/// no engine (widget tests).
class PlayerVideoSurface extends StatelessWidget {
  const PlayerVideoSurface({
    super.key,
    required this.videoId,
    required this.controller,
    required this.webStartSeconds,
  });

  final String videoId;

  /// The device engine; null on the web and in tests.
  final YoutubePlayerController? controller;

  /// Where the web embed starts. The embed has no bridge to seek in place,
  /// so a timestamp seek changes this and the embed is rebuilt there.
  final int webStartSeconds;

  @override
  Widget build(BuildContext context) {
    final controller = this.controller;
    final Widget player;
    if (kIsWeb) {
      // Keyed on the start position: a timestamp seek bumps
      // webStartSeconds, and the fresh key rebuilds the iframe at that
      // moment — the embed has no JS bridge to seek in place.
      player = YoutubeWebEmbed(
        key: ValueKey('yt-web-$videoId-$webStartSeconds'),
        videoId: videoId,
        startSeconds: webStartSeconds,
      );
    } else if (controller != null) {
      player = YoutubePlayer(
        key: ValueKey('yt-$videoId'),
        controller: controller,
      );
    } else {
      // debugDisableVideoEngine: chrome renders, no engine runs.
      player = ColoredBox(color: context.k.ink);
    }
    // The embed is a NATIVE platform view (WebView). Android composites those
    // outside the Flutter layer, so neither ClipRRect nor
    // Clip.antiAliasWithSaveLayer rounds it - verified on device, the corners
    // stayed hard, which is what made the video read as "slapped on" beside
    // the rounded artwork (tester feedback).
    // So the rounding is painted ON TOP instead: four corner slivers in the
    // page colour behind the video, over the video.
    // Flat, like the artwork: no glow under the frame.
    final pageColor = context.k.bg;
    return Stack(
      children: [
        AspectRatio(aspectRatio: 16 / 9, child: player),
        // Never steal taps from the player controls underneath.
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: KCornerMask(radius: KRadius.card, color: pageColor),
            ),
          ),
        ),
      ],
    );
  }
}
