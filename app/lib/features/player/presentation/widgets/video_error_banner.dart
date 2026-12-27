import 'package:flutter/material.dart';

import 'package:kharis_app/ui/components/components.dart';

/// Why the video engine is showing its error banner.
enum VideoProblem { notEmbeddable, unavailable, failed, stalled, stopped }

/// Why the video will not play, with the two ways forward: hear the same
/// message instead, or try the video again in the app.
class VideoErrorBanner extends StatelessWidget {
  const VideoErrorBanner({
    super.key,
    required this.problem,
    required this.onRetry,
    this.onListen,
  });

  final VideoProblem problem;

  /// Tries the video again in the app (it never leaves for YouTube).
  final VoidCallback onRetry;

  /// Plays the message's audio recording instead; null when it has none.
  final VoidCallback? onListen;

  String get _message => switch (problem) {
    VideoProblem.notEmbeddable => 'This video can’t be played inside the app.',
    VideoProblem.unavailable => 'This video is no longer on YouTube.',
    VideoProblem.failed => 'This video couldn’t be played.',
    VideoProblem.stalled => 'This video is taking too long to start.',
    VideoProblem.stopped => 'This video stopped loading.',
  };

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.x3),
      child: KErrorBanner(
        message: _message,
        actions: [
          if (onListen != null)
            KBannerAction(label: 'Listen instead', onPressed: onListen),
          KBannerAction(label: 'Try again', onPressed: onRetry),
        ],
      ),
    );
  }
}
