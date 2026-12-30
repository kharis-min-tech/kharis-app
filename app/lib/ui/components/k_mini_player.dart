import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../theme/kharis_theme.dart';
import 'k_icon.dart';
import 'k_icon_button.dart';
import 'k_player_controls.dart';
import 'k_progress_bar.dart';
import 'k_thumbnail.dart';

/// The mini player: a floating surface card that sits above the nav, with
/// the artwork, the title, play or pause, close, and the progress along its
/// bottom edge. It only draws what it is given; playback lives elsewhere.
///
/// Without [closeButton] it is the listener's bar (M2): Share (with
/// [onShare]) then a round filled Play. Close is then the card's
/// screen-reader action, and the host closes it on a swipe down.
class KMiniPlayer extends StatelessWidget {
  const KMiniPlayer({
    super.key,
    required this.title,
    required this.progress,
    required this.playing,
    required this.onPlayPause,
    required this.onClose,
    this.subtitle,
    this.artwork,
    this.onTap,
    this.playLabel = 'Play',
    this.pauseLabel = 'Pause',
    this.closeLabel = 'Close player',
    this.closeButton = true,
    this.onShare,
    this.shareLabel = 'Share',
  });

  /// Shows Close beside a plain Play; false is the M2 layout.
  final bool closeButton;

  /// Shares the message, in the M2 layout. Null hides it.
  final VoidCallback? onShare;
  final String shareLabel;

  final String title;
  final String? subtitle;

  /// Null shows the surface2 placeholder.
  final ImageProvider? artwork;

  /// From 0 to 1.
  final double progress;
  final bool playing;
  final VoidCallback? onPlayPause;
  final VoidCallback? onClose;

  /// Opens the full player.
  final VoidCallback? onTap;
  final String playLabel;
  final String pauseLabel;
  final String closeLabel;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    const radius = BorderRadius.all(Radius.circular(KRadius.card));
    final listener = !closeButton;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: k.surface,
        borderRadius: radius,
        border: Border.all(color: k.border),
        boxShadow: context.isDarkTheme
            ? KShadow.floatingDark
            : KShadow.floatingLight,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                onTap: onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: KSize.listRow),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: KSpace.md,
                      end: KSpace.xs,
                    ),
                    child: Row(
                      children: [
                        KThumbnail(image: artwork),
                        const SizedBox(width: KSpace.lg),
                        Expanded(
                          child: MergeSemantics(
                            child: Semantics(
                              button: onTap != null,
                              customSemanticsActions:
                                  listener && onClose != null
                                  ? {
                                      CustomSemanticsAction(label: closeLabel):
                                          onClose!,
                                    }
                                  : null,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: KharisText.itemTitle.copyWith(
                                      color: k.text,
                                    ),
                                  ),
                                  if (subtitle != null)
                                    Text(
                                      subtitle!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: KharisText.caption.copyWith(
                                        color: k.muted,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (listener) ...[
                          if (onShare != null) ...[
                            KIconButton(
                              key: const Key('mini-player-share'),
                              icon: KIcons.share,
                              label: shareLabel,
                              onPressed: onShare,
                            ),
                            const SizedBox(width: KSpace.xs),
                          ],
                          KPlayButton(
                            key: const Key('mini-player-play'),
                            playing: playing,
                            size: KSize.touchMin,
                            playLabel: playLabel,
                            pauseLabel: pauseLabel,
                            onPressed: onPlayPause,
                          ),
                          const SizedBox(width: KSpace.xs),
                        ] else ...[
                          KIconButton(
                            icon: playing ? KIcons.pause : KIcons.play,
                            label: playing ? pauseLabel : playLabel,
                            onPressed: onPlayPause,
                          ),
                          KIconButton(
                            icon: KIcons.close,
                            label: closeLabel,
                            onPressed: onClose,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              KProgressBar(value: progress, rounded: false),
            ],
          ),
        ),
      ),
    );
  }
}
