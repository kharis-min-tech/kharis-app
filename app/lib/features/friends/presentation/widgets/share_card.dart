import 'package:flutter/material.dart';

import 'package:kharis_app/ui/components/components.dart';

import '../../data/friend_models.dart';

/// One thing shared between the member and a friend: who sent it and when,
/// their note, then the verse, plan or message with its action. What the
/// friend sent can be liked; what the member sent shows whether it was.
class ShareCard extends StatelessWidget {
  const ShareCard({
    super.key,
    required this.share,
    required this.senderName,
    required this.when,
    required this.onOpen,
    this.onLike,
    this.onJoinPlan,
    this.onPlan = false,
  });

  final FriendShare share;

  /// "You" or the friend's first name.
  final String senderName;

  /// "3 h ago".
  final String when;

  /// Opens the verse, plan or message.
  final VoidCallback onOpen;

  /// Likes or unlikes; null for what the member sent.
  final ValueChanged<bool>? onLike;

  /// Starts a plan someone was invited to; null when it cannot be joined.
  final VoidCallback? onJoinPlan;

  /// For a plan: whether the member is already on it.
  final bool onPlan;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final note = share.note;
    final label = switch (share.kind) {
      ShareKind.verse => 'Verse',
      ShareKind.plan => 'Plan invitation',
      ShareKind.message => 'Message',
      ShareKind.note => 'Encouragement',
    };

    return KCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$senderName · $label · $when',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KharisText.caption.copyWith(color: k.muted),
                ),
              ),
              if (onLike != null)
                KIconButton(
                  key: Key('share-like-${share.id}'),
                  icon: share.liked ? KIcons.heartFilled : KIcons.heart,
                  label: share.liked ? 'Unlike' : 'Like',
                  color: share.liked ? k.primaryText : k.muted,
                  onPressed: () => onLike!(!share.liked),
                )
              else if (share.liked)
                Text(
                  'Liked',
                  style: KharisText.caption.copyWith(color: k.primaryText),
                ),
            ],
          ),
          if (note != null) ...[
            const SizedBox(height: KSpace.sm),
            Text(note, style: KharisText.body.copyWith(color: k.text)),
          ],
          if (share.kind != ShareKind.note) ...[
            const SizedBox(height: KSpace.md),
            _Subject(share: share, onOpen: onOpen),
          ],
          if (share.kind == ShareKind.plan) ...[
            const SizedBox(height: KSpace.md),
            if (!share.fromMe && !onPlan && onJoinPlan != null)
              KButton(
                key: Key('share-join-${share.id}'),
                label: 'Join plan',
                expand: true,
                onPressed: onJoinPlan,
              )
            else
              KButton(
                key: Key('share-open-${share.id}'),
                label: onPlan ? 'Open plan' : 'View plan',
                variant: KButtonVariant.outline,
                expand: true,
                onPressed: onOpen,
              ),
          ],
        ],
      ),
    );
  }
}

/// The verse, plan or message, tappable.
class _Subject extends StatelessWidget {
  const _Subject({required this.share, required this.onOpen});

  final FriendShare share;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final title = share.title ?? '';
    final body = share.body;

    if (share.kind == ShareKind.verse) {
      return Semantics(
        button: true,
        child: InkWell(
          key: Key('share-subject-${share.id}'),
          onTap: onOpen,
          borderRadius: const BorderRadius.all(Radius.circular(KRadius.tile)),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: k.surface2,
              borderRadius: const BorderRadius.all(
                Radius.circular(KRadius.tile),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(KSpace.x3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (body != null)
                    Text(
                      body,
                      style: KharisText.reading.copyWith(color: k.text),
                    ),
                  const SizedBox(height: KSpace.xs),
                  Text(
                    title,
                    style: KharisText.itemTitle.copyWith(color: k.primaryText),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return KListRow(
      key: Key('share-subject-${share.id}'),
      title: title,
      meta: body,
      leading: KIconTile(
        share.kind == ShareKind.plan ? KIcons.bookOpen : KIcons.playCircle,
      ),
      showChevron: share.kind == ShareKind.message,
      onTap: share.kind == ShareKind.message ? onOpen : null,
    );
  }
}
