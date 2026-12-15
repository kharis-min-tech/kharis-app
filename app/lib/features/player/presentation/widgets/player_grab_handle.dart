import 'package:flutter/material.dart';

import 'package:kharis_app/ui/components/components.dart';

/// The grab handle at the top of the full player. The player rises over the
/// app (`KRisingRoute`) with no back button: dragging it down from the top
/// (the handle included) or the system back closes it, and the handle makes
/// that gesture discoverable. The route does the dragging; a tap here closes
/// the player as well, and screen readers get it as a "Close player" button.
class PlayerGrabHandle extends StatelessWidget {
  const PlayerGrabHandle({super.key, required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Close player',
      onTap: onClose,
      excludeSemantics: true,
      child: GestureDetector(
        key: const Key('player-grab-handle'),
        behavior: HitTestBehavior.opaque,
        onTap: onClose,
        child: SizedBox(
          height: KSize.touchMin,
          width: double.infinity,
          child: Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: context.k.muted,
                borderRadius: const BorderRadius.all(
                  Radius.circular(KRadius.xs),
                ),
              ),
              child: const SizedBox(
                width: KSize.sheetHandleWidth,
                height: KSize.sheetHandleHeight,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
