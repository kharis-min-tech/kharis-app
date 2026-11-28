import 'package:flutter/material.dart';

import '../../theme/kharis_theme.dart';
import 'k_badge.dart';
import 'k_corner_mask.dart';
import 'k_icon.dart';
import 'k_thumbnail.dart';

/// Image shapes: artwork is square, video is 16:9, Shorts are 9:16.
enum KMediaAspect {
  square(1),
  video(16 / 9),
  short(9 / 16);

  const KMediaAspect(this.ratio);

  /// Width divided by height.
  final double ratio;
}

/// An image tile with a title and a meta line below it, and an optional
/// duration badge in the bottom-right corner of the image. Read as one item.
///
/// While [preview] runs (0 to 1) the image slowly zooms and a thin bar along
/// the top of it fills, so a carousel can show which tile it is previewing
/// before it moves on. A [previewVideo] sits under the image, which fades
/// away once [previewVideoShowing] says the video is really playing, so a
/// loading video never shows as a black box.
class KMediaTile extends StatelessWidget {
  const KMediaTile({
    super.key,
    required this.title,
    this.meta,
    this.image,
    this.duration,
    this.aspect = KMediaAspect.square,
    this.onTap,
    this.preview,
    this.previewVideo,
    this.previewVideoShowing = false,
    this.previewSoundOn = false,
    this.onPreviewSound,
  });

  /// How far the image zooms by the end of a [preview].
  static const double _previewZoom = 0.08;
  static const double _previewBar = 3;

  final String title;
  final String? meta;

  /// Null shows the surface2 placeholder.
  final ImageProvider? image;

  /// For example "52 min".
  final String? duration;
  final KMediaAspect aspect;
  final VoidCallback? onTap;

  /// Progress of the preview on this tile; null when it is not previewed.
  final Animation<double>? preview;

  /// A muted video of this item, shown during a [preview].
  final Widget? previewVideo;

  /// Whether [previewVideo] has moving pictures yet.
  final bool previewVideoShowing;

  /// Whether [previewVideo] plays with sound. Shown on the sound button.
  final bool previewSoundOn;

  /// Turns the [previewVideo]'s sound on or off. Null hides the button.
  final VoidCallback? onPreviewSound;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    const radius = BorderRadius.all(Radius.circular(KRadius.tile));

    final tile = MergeSemantics(
      child: Semantics(
        button: onTap != null,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                AspectRatio(
                  aspectRatio: aspect.ratio,
                  child: ClipRRect(
                    borderRadius: radius,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ?previewVideo,
                        AnimatedOpacity(
                          opacity: previewVideo != null && previewVideoShowing
                              ? 0
                              : 1,
                          // Fades away once the video plays; back at once
                          // when it stops, over the player's pause icon.
                          duration: previewVideo != null && previewVideoShowing
                              ? KMotion.fast
                              : Duration.zero,
                          child: preview == null
                              ? KImageFill(image: image)
                              : AnimatedBuilder(
                                  animation: preview!,
                                  builder: (context, child) => Transform.scale(
                                    scale: 1 + _previewZoom * preview!.value,
                                    child: child,
                                  ),
                                  child: KImageFill(image: image),
                                ),
                        ),
                        if (preview case final p?)
                          PositionedDirectional(
                            key: const Key('media-tile-preview'),
                            start: KSpace.sm,
                            end: KSpace.sm,
                            top: KSpace.sm,
                            child: ClipRRect(
                              borderRadius: const BorderRadius.all(
                                Radius.circular(KRadius.xs),
                              ),
                              child: AnimatedBuilder(
                                animation: p,
                                builder: (context, _) =>
                                    LinearProgressIndicator(
                                      value: p.value,
                                      minHeight: _previewBar,
                                      backgroundColor: k.inverse.withValues(
                                        alpha: KRatio.badgeScrim,
                                      ),
                                      valueColor: AlwaysStoppedAnimation(
                                        k.onInverse,
                                      ),
                                    ),
                              ),
                            ),
                          ),
                        if (duration != null)
                          PositionedDirectional(
                            end: KSpace.sm,
                            bottom: KSpace.sm,
                            child: KBadge(duration!),
                          ),
                        // Android does not clip the video's native view.
                        if (previewVideo != null)
                          IgnorePointer(
                            child: CustomPaint(
                              painter: KCornerMask(
                                radius: KRadius.tile,
                                color: k.bg,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: KSpace.md),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: KharisText.itemTitle.copyWith(color: k.text),
                ),
                if (meta != null)
                  Text(
                    meta!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KharisText.caption.copyWith(color: k.muted),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (previewVideo == null || onPreviewSound == null) return tile;

    // Outside the merged tile, so a screen reader reaches it on its own.
    return Stack(
      children: [
        tile,
        PositionedDirectional(
          start: 0,
          end: 0,
          top: 0,
          child: AspectRatio(
            aspectRatio: aspect.ratio,
            child: Align(
              alignment: AlignmentDirectional.bottomStart,
              child: _SoundButton(on: previewSoundOn, onTap: onPreviewSound!),
            ),
          ),
        ),
      ],
    );
  }
}

/// A round sound toggle in the corner of a previewing tile, on a scrim like
/// the duration badge, inside a full-size touch target.
class _SoundButton extends StatelessWidget {
  const _SoundButton({required this.on, required this.onTap});

  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Semantics(
      button: true,
      label: on ? 'Mute' : 'Turn sound on',
      child: GestureDetector(
        key: const Key('media-tile-sound'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox.square(
          dimension: KSize.touchMin,
          child: Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: k.inverse.withValues(alpha: KRatio.badgeScrim),
                shape: BoxShape.circle,
              ),
              child: Padding(
                padding: const EdgeInsets.all(KSpace.xs),
                child: KIcon(
                  on ? KLucide.soundOn : KLucide.soundOff,
                  size: KSize.iconSm,
                  color: k.onInverse,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
