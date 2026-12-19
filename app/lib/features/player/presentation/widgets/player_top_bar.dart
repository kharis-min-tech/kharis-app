import 'package:flutter/material.dart';

import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/ui/components/components.dart';

/// The bar across the top of the full player: a visible Close (⌄) on the
/// left, and the series or topic the message belongs to in the middle (a
/// tap opens its messages). With [onMore], a ⋯ on the right opens the
/// player's More options.
///
/// The player rises over the app and also closes with a drag down from the
/// top, or the system Back; the button is there because a swipe alone is
/// easy to miss and hard for some people to make (NN/g on sheets).
class PlayerTopBar extends StatelessWidget {
  const PlayerTopBar({
    super.key,
    required this.onClose,
    this.sermon,
    this.openCollection,
    this.onMore,
  });

  /// Opens More options; null leaves the right side empty.
  final VoidCallback? onMore;

  final VoidCallback onClose;

  /// The message on screen; null shows the bar with Close alone.
  final Sermon? sermon;

  /// Opens the series or topic a label names, or null when it names
  /// nothing to open.
  final VoidCallback? Function(String label)? openCollection;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final sermon = this.sermon;
    final label = (sermon?.series ?? sermon?.category ?? '').trim();
    final open = sermon == null ? null : openCollection?.call(label);
    final overline = (label.isEmpty ? 'Now playing' : label).toUpperCase();

    return SizedBox(
      height: KSize.touchMin + KSpace.xs,
      child: Row(
        children: [
          const SizedBox(width: KSpace.xs),
          KIconButton(
            key: const Key('player-close'),
            icon: KIcons.chevronDown,
            label: 'Close player',
            onPressed: onClose,
          ),
          Expanded(
            child: sermon == null
                ? const SizedBox.shrink()
                : Semantics(
                    button: open != null,
                    label: open == null ? null : 'Open $label',
                    excludeSemantics: open != null,
                    child: GestureDetector(
                      key: const Key('player-header-collection'),
                      onTap: open,
                      behavior: HitTestBehavior.opaque,
                      child: SizedBox(
                        height: KSize.touchMin,
                        child: Center(
                          child: Text(
                            overline,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: KharisText.overline.copyWith(color: k.muted),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
          if (onMore != null) ...[
            KIconButton(
              key: const Key('player-more'),
              icon: KIcons.ellipsis,
              label: 'More options',
              onPressed: onMore,
            ),
            const SizedBox(width: KSpace.xs),
          ] else
            // Balances Close so the series name sits in the middle.
            const SizedBox(width: KSize.touchMin + KSpace.xs),
        ],
      ),
    );
  }
}
