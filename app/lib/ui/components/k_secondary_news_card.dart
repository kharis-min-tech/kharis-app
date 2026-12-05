import 'package:flutter/widgets.dart';

import '../../theme/kharis_theme.dart';
import 'k_card.dart';
import 'k_icon.dart';
import 'k_thumbnail.dart';

/// A branch news item in a list: the date block on primaryTint, the title,
/// a two-line snippet of the body and a link naming the action. With an
/// [image], the photo runs across the top with the date on it. The whole
/// card is one target and reads as one item.
class KAnnouncementCard extends StatelessWidget {
  const KAnnouncementCard({
    super.key,
    required this.month,
    required this.day,
    required this.title,
    required this.actionLabel,
    required this.onTap,
    this.snippet,
    this.dateSemanticLabel,
    this.image,
  });

  /// The announcement's photo; null keeps the date beside the text.
  final ImageProvider? image;

  static const double _imageHeight = 116;

  /// Short month, for example "Nov".
  final String month;

  /// Day of the month, for example "15".
  final String day;
  final String title;

  /// The start of the body. At most two lines are shown.
  final String? snippet;

  /// What tapping does, for example "Read more". Starts with a verb.
  final String actionLabel;
  final VoidCallback? onTap;

  /// How the date is read aloud; defaults to "[day] [month]".
  final String? dateSemanticLabel;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final date = dateSemanticLabel ?? '$day $month';

    if (image != null) return _withImage(context, date);

    return KCard(
      padding: const EdgeInsets.all(KSpace.xxl),
      onTap: onTap,
      semanticLabel: [title, date, ?snippet, actionLabel].join('. '),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: k.primaryTint,
              borderRadius: const BorderRadius.all(
                Radius.circular(KRadius.tile),
              ),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: KSize.dateBlockWidth,
                minHeight: KSize.dateBlockHeight,
              ),
              child: Padding(
                padding: const EdgeInsets.all(KSpace.xs),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      month,
                      style: KharisText.small.copyWith(color: k.primaryText),
                    ),
                    Text(
                      day,
                      style: KharisText.section.copyWith(color: k.primaryText),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: KSpace.xl),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: KharisText.title.copyWith(color: k.text),
                ),
                if (snippet != null) ...[
                  const SizedBox(height: KSpace.xxs),
                  Text(
                    snippet!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: KharisText.body.copyWith(color: k.muted),
                  ),
                ],
                const SizedBox(height: KSpace.md),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        actionLabel,
                        style: KharisText.link.copyWith(color: k.primaryText),
                      ),
                    ),
                    const SizedBox(width: KSpace.xxs),
                    KIcon(
                      KIcons.chevronRight,
                      size: KSize.iconXs,
                      color: k.primaryText,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _withImage(BuildContext context, String date) {
    final k = context.k;
    return KCard(
      padding: EdgeInsets.zero,
      onTap: onTap,
      semanticLabel: [title, date, ?snippet, actionLabel].join('. '),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: _imageHeight,
            child: Stack(
              fit: StackFit.expand,
              children: [
                KImageFill(image: image),
                PositionedDirectional(
                  start: KSpace.xl,
                  top: KSpace.xl,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: k.surface,
                      borderRadius: const BorderRadius.all(
                        Radius.circular(KRadius.tile),
                      ),
                    ),
                    child: SizedBox(
                      width: KSize.dateBlockWidth - KSpace.sm,
                      height: KSize.dateBlockHeight - KSpace.sm,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            month.toUpperCase(),
                            textScaler: TextScaler.noScaling,
                            style: KharisText.small.copyWith(
                              color: k.primaryText,
                            ),
                          ),
                          Text(
                            day,
                            textScaler: TextScaler.noScaling,
                            style: KharisText.section.copyWith(
                              color: k.text,
                              height: 1,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              KSpace.x3,
              KSpace.xxl,
              KSpace.x3,
              KSpace.x3,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: KharisText.title.copyWith(color: k.text),
                ),
                if (snippet != null) ...[
                  const SizedBox(height: KSpace.sm),
                  Text(
                    snippet!,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: KharisText.meta.copyWith(color: k.muted),
                  ),
                ],
                const SizedBox(height: KSpace.md),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        actionLabel,
                        style: KharisText.link.copyWith(color: k.primaryText),
                      ),
                    ),
                    const SizedBox(width: KSpace.xxs),
                    KIcon(
                      KIcons.chevronRight,
                      size: KSize.iconXs,
                      color: k.primaryText,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
