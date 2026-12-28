import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/ui/components/components.dart';

import '../../providers/friends_providers.dart';

/// "Sample data": shown at the top of Friends (and Notes) while the people
/// on screen are the debug build's sample friends, not real members. Nothing
/// otherwise.
class SampleDataBanner extends ConsumerWidget {
  const SampleDataBanner({super.key, this.padding = EdgeInsets.zero});

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(friendsSampleDataProvider)) return const SizedBox.shrink();
    final k = context.k;
    return Padding(
      padding: padding,
      child: Semantics(
        container: true,
        label: "Sample data. These people aren't real.",
        child: ExcludeSemantics(
          child: Container(
            key: const Key('friends-sample-banner'),
            padding: const EdgeInsets.symmetric(
              horizontal: KSpace.x3,
              vertical: KSpace.md,
            ),
            decoration: BoxDecoration(
              color: k.highlightTint,
              borderRadius: BorderRadius.circular(KRadius.card),
            ),
            child: Row(
              children: [
                KIcon(KIcons.help, color: k.highlightText),
                const SizedBox(width: KSpace.md),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: 'Sample data. ',
                          style: KharisText.caption.copyWith(
                            color: k.highlightText,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        TextSpan(
                          text:
                              "These people aren't real. Real friends show "
                              'here once Friends is live.',
                          style: KharisText.caption.copyWith(
                            color: k.highlightText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Sample" next to a sample person, so no one mistakes them for a member.
class SampleTag extends ConsumerWidget {
  const SampleTag({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(friendsSampleDataProvider)) return const SizedBox.shrink();
    return const KBadge('Sample', variant: KBadgeVariant.newItem);
  }
}
