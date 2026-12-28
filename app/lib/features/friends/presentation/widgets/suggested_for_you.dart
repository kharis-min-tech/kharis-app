import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/shared/network/api_error.dart';
import 'package:kharis_app/ui/components/components.dart';

import '../../data/friend_models.dart';
import '../../providers/friends_providers.dart';
import '../../providers/suggestions_provider.dart';
import '../friend_routes.dart';
import 'sample_data_banner.dart';

/// Width of one suggestion card.
const double kSuggestionCardWidth = 156;

/// "Suggested for you": People You May Know as cards side by side, on Home
/// under Moments and on Friends. It keeps loading more as the member
/// scrolls. Each card has Add (then "Requested") and a cross to remove it.
/// Renders nothing while Friends is off, for guests, and when there is no
/// one to suggest.
class SuggestedForYou extends ConsumerWidget {
  const SuggestedForYou({
    super.key,
    this.padding = EdgeInsets.zero,
    this.showSeeAll = true,
  });

  /// Around the whole section; the cards themselves run edge to edge.
  final EdgeInsetsGeometry padding;

  /// "See all" opens Find friends.
  final bool showSeeAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(friendsModeProvider);
    if (mode == FriendsMode.off || mode == FriendsMode.signedOut) {
      return const SizedBox.shrink();
    }
    final async = ref.watch(friendSuggestionsProvider);
    final state = async.valueOrNull;
    if (state == null && async.hasError) return const SizedBox.shrink();
    if (state != null && state.items.isEmpty && !state.hasMore) {
      return const SizedBox.shrink();
    }

    final notifier = ref.read(friendSuggestionsProvider.notifier);
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
    final height = 252.0 * scale;
    final items = state?.items ?? const <FriendCandidate>[];
    final loadingTail = state == null || state.hasMore;

    return Padding(
      key: const Key('suggested-for-you'),
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.gutter),
            child: KSectionHeader(
              title: 'Suggested for you',
              actionLabel: showSeeAll ? 'See all' : null,
              onAction: showSeeAll
                  ? () => unawaited(context.push(kFindFriendsPath))
                  : null,
            ),
          ),
          SizedBox(
            height: height,
            child: ListView.separated(
              key: const Key('suggested-for-you-list'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: KSpace.gutter),
              itemCount: items.length + (loadingTail ? 1 : 0),
              separatorBuilder: (_, _) => const SizedBox(width: KSpace.lg),
              itemBuilder: (context, i) {
                if (i >= items.length) {
                  // The end of what is loaded: ask for more.
                  if (state != null) {
                    WidgetsBinding.instance.addPostFrameCallback(
                      (_) => unawaited(notifier.loadMore()),
                    );
                  }
                  return const KSkeleton(
                    key: Key('suggested-for-you-loading'),
                    width: kSuggestionCardWidth,
                    height: double.infinity,
                  );
                }
                final person = items[i];
                notifier.markSeen(person.id);
                if (i >= items.length - 3 && state?.hasMore == true) {
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => unawaited(notifier.loadMore()),
                  );
                }
                return SizedBox(
                  width: kSuggestionCardWidth,
                  child: SuggestionCard(
                    key: Key('suggestion-${person.id}'),
                    person: person,
                    onAdd: () => _add(context, ref, person),
                    onDismiss: () => unawaited(notifier.dismiss(person.id)),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  static Future<void> _add(
    BuildContext context,
    WidgetRef ref,
    FriendCandidate person,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await ref
          .read(friendSuggestionsProvider.notifier)
          .add(person.id);
      if (result == AddFriendResult.accepted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('You and ${person.name} are now friends'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(ApiError.describe(error)),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }
}

/// One suggestion: photo, name, why they are suggested, Add, and a cross.
class SuggestionCard extends StatelessWidget {
  const SuggestionCard({
    super.key,
    required this.person,
    required this.onAdd,
    required this.onDismiss,
  });

  final FriendCandidate person;
  final VoidCallback onAdd;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return KCard(
      padding: const EdgeInsets.fromLTRB(
        KSpace.md,
        KSpace.md,
        KSpace.md,
        KSpace.md,
      ),
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: KSpace.md),
              Center(
                child: KAvatar(
                  initial: person.initial,
                  imageUrl: person.imageUrl,
                  size: KSize.artwork,
                ),
              ),
              const SizedBox(height: KSpace.md),
              // Whatever room is left: a long name or reason is cut short
              // rather than pushing Add out of the card.
              Expanded(
                child: ClipRect(
                  child: Column(
                    children: [
                      Text(
                        person.name,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: KharisText.itemTitle.copyWith(color: k.text),
                      ),
                      const SizedBox(height: KSpace.xs),
                      Text(
                        person.reasonText,
                        key: Key('suggestion-reason-${person.id}'),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: KharisText.meta.copyWith(color: k.muted),
                      ),
                      const SampleTag(),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: KSpace.md),
              _AddButton(person: person, onAdd: onAdd),
            ],
          ),
          Positioned(
            top: -KSpace.md,
            right: -KSpace.md,
            child: KIconButton(
              key: Key('suggestion-dismiss-${person.id}'),
              icon: KIcons.close,
              label: 'Remove ${person.name} from suggestions',
              onPressed: onDismiss,
            ),
          ),
        ],
      ),
    );
  }
}

/// Add, or where things stand once the member has.
class _AddButton extends StatelessWidget {
  const _AddButton({required this.person, required this.onAdd});

  final FriendCandidate person;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return switch (person.relation) {
      PersonRelation.none || PersonRelation.incoming => KButton(
        key: Key('suggestion-add-${person.id}'),
        label: person.relation == PersonRelation.incoming ? 'Accept' : 'Add',
        icon: KIcons.plus,
        expand: true,
        onPressed: onAdd,
      ),
      PersonRelation.outgoing => KButton(
        key: Key('suggestion-requested-${person.id}'),
        label: 'Requested',
        variant: KButtonVariant.outline,
        expand: true,
        onPressed: null,
      ),
      PersonRelation.friend => KButton(
        key: Key('suggestion-friends-${person.id}'),
        label: 'Friends',
        icon: KIcons.check,
        variant: KButtonVariant.tonal,
        expand: true,
        onPressed: null,
      ),
    };
  }
}
