import 'dart:math' as math;

import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter/material.dart';

import 'package:kharis_app/features/player/presentation/widgets/download_button.dart';
import 'package:kharis_app/features/player/presentation/widgets/like_button.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/widgets/artwork_image.dart';
import 'package:kharis_app/ui/components/components.dart';

/// The message's artwork: square and centred, sized so the controls and the
/// top of the About card below still fit on the first screen.
class PlayerArtwork extends StatelessWidget {
  const PlayerArtwork({super.key, required this.sermon});

  final Sermon sermon;

  /// The most of the screen's width the artwork may take.
  static const double maxWidthFraction = 0.7;

  /// The most of the screen's height the artwork may take.
  static const double maxHeightFraction = 0.32;

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final side = math.min(
      screen.width * maxWidthFraction,
      screen.height * maxHeightFraction,
    );
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: side),
        child: AspectRatio(
          aspectRatio: 1,
          child: ArtworkImage(
            url: sermon.artworkUrl,
            gradientIndex: sermon.artworkColor ?? 0,
            radius: KRadius.card,
          ),
        ),
      ),
    );
  }
}

/// The series or topic as an overline (a tap opens its messages), the title
/// with the save actions beside it, then who preached it.
class PlayerHeader extends StatefulWidget {
  const PlayerHeader({
    super.key,
    required this.sermon,
    required this.downloadable,
    required this.openCollection,
  });

  final Sermon sermon;

  /// What Download saves: the message's audio recording when it has one.
  final Sermon downloadable;

  /// Opens the series or topic a label names, or null when it names
  /// nothing to open.
  final VoidCallback? Function(String label) openCollection;

  @override
  State<PlayerHeader> createState() => _PlayerHeaderState();
}

class _PlayerHeaderState extends State<PlayerHeader> {
  /// Taps on the series or topic named under the title.
  final TapGestureRecognizer _extraRecognizer = TapGestureRecognizer();

  @override
  void dispose() {
    _extraRecognizer.dispose();
    super.dispose();
  }

  /// [_extraRecognizer] aimed at [label]'s messages; null when it names
  /// nothing to open.
  TapGestureRecognizer? _extraTap(String label) {
    final open = widget.openCollection(label);
    if (open == null) return null;
    return _extraRecognizer..onTap = open;
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final sermon = widget.sermon;
    final label = (sermon.series ?? sermon.category ?? '').trim();
    final overline = (label.isEmpty ? 'Now playing' : label).toUpperCase();
    final open = widget.openCollection(label);
    final speaker = sermon.speaker.trim();
    // The overline already names the series, so the topic trails the speaker.
    final extra = (sermon.category ?? sermon.series ?? '').trim();
    final hasExtra = extra.isNotEmpty && extra != speaker;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: open != null,
          label: open == null ? null : 'Open $label',
          excludeSemantics: open != null,
          child: GestureDetector(
            key: const Key('player-header-collection'),
            onTap: open,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: KSpace.xs),
              child: Text(
                overline,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: KharisText.overline.copyWith(color: k.muted),
              ),
            ),
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                sermon.title,
                style: KharisText.headline.copyWith(color: k.text),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: KSpace.md),
            DownloadButton(sermon: widget.downloadable),
            LikeButton(sermon: sermon),
          ],
        ),
        if (speaker.isNotEmpty || hasExtra)
          // One line: the speaker, then the series or topic.
          Text.rich(
            TextSpan(
              children: [
                if (speaker.isNotEmpty) TextSpan(text: speaker),
                if (speaker.isNotEmpty && hasExtra) const TextSpan(text: ' · '),
                if (hasExtra)
                  TextSpan(text: extra, recognizer: _extraTap(extra)),
              ],
            ),
            style: KharisText.meta.copyWith(color: k.muted),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    );
  }
}
