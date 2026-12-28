import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../theme/kharis_theme.dart';

/// A person's initial in a circle on the primary tint, [size] across
/// (40 by default, a list row's leading size), or their photo when there is
/// an [imageUrl] (the initial shows while it loads and if it fails).
/// Decorative: the name next to it says who it is.
class KAvatar extends StatelessWidget {
  const KAvatar({
    super.key,
    required this.initial,
    this.size = KSize.thumb,
    this.imageUrl,
  });

  /// One letter, usually the first of their name.
  final String initial;
  final double size;

  /// Their profile photo, if they have one.
  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final letter = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: k.primaryTint, shape: BoxShape.circle),
      child: Text(
        initial.toUpperCase(),
        textScaler: TextScaler.noScaling,
        style:
            (size >= KSize.artwork ? KharisText.headline : KharisText.itemTitle)
                .copyWith(color: k.primaryText),
      ),
    );
    final url = imageUrl;
    return ExcludeSemantics(
      child: url == null || url.isEmpty
          ? letter
          : ClipOval(
              child: CachedNetworkImage(
                imageUrl: url,
                width: size,
                height: size,
                fit: BoxFit.cover,
                placeholder: (_, _) => letter,
                errorWidget: (_, _, _) => letter,
              ),
            ),
    );
  }
}
