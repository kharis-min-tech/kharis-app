import 'package:flutter/material.dart';

import '../../theme/kharis_theme.dart';

/// A person's initial in a circle on the primary tint, [size] across
/// (40 by default, a list row's leading size). Decorative: the name next to
/// it says who it is.
class KAvatar extends StatelessWidget {
  const KAvatar({super.key, required this.initial, this.size = KSize.thumb});

  /// One letter, usually the first of their name.
  final String initial;
  final double size;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: k.primaryTint, shape: BoxShape.circle),
        child: Text(
          initial.toUpperCase(),
          textScaler: TextScaler.noScaling,
          style:
              (size >= KSize.artwork
                      ? KharisText.headline
                      : KharisText.itemTitle)
                  .copyWith(color: k.primaryText),
        ),
      ),
    );
  }
}
