import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'package:kharis_app/features/plans/data/reading_plans.dart';
import 'package:kharis_app/features/plans/providers/plan_providers.dart';
import 'package:kharis_app/shared/providers/clock_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import '../../data/friend_models.dart';
import '../../providers/friends_providers.dart';
import '../../providers/nudges_providers.dart';
import '../friend_routes.dart';
import '../widgets/nudge_widgets.dart';
import '../widgets/friend_notes.dart';
import '../widgets/friend_plans.dart';
import '../widgets/send_to_friends_sheet.dart';
import '../widgets/share_card.dart';

/// One friend (`/friends/:id`): who they are, a few words to send them, the
/// plans they are on, an invitation to a plan, and everything the two have
/// shared, newest first. A request shows Accept and Decline (or Cancel)
/// instead.
class FriendScreen extends ConsumerStatefulWidget {
  const FriendScreen({super.key, required this.friendId});

  final String friendId;

  @override
  ConsumerState<FriendScreen> createState() => _FriendScreenState();
}

class _FriendScreenState extends ConsumerState<FriendScreen> {
  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    // Opening the friend counts as seeing what they sent.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          ref.read(friendsRepositoryProvider).markSeen(widget.friendId),
        );
      }
    });
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _sendNote() {
    final text = _note.text.trim();
    if (text.isEmpty) return;
    unawaited(
      ref.read(friendsRepositoryProvider).share({
        widget.friendId,
      }, ShareDraft.note(text)),
    );
    _note.clear();
    FocusScope.of(context).unfocus();
  }

  Future<void> _invite() async {
    final plan = await showKBottomSheet<ReadingPlan>(
      context: context,
      title: 'Invite to a plan',
      builder: (_) => const _PlanPicker(),
    );
    if (plan == null || !mounted) return;
    await showSendToFriendsSheet(
      context,
      draft: ShareDraft.plan(planId: plan.id, title: plan.title),
      preselected: {widget.friendId},
    );
  }

  Future<void> _remove(Friend friend) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${friend.firstName}?'),
        content: const Text(
          'You will stop seeing each other’s plans, and what you shared '
          'will be removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep'),
          ),
          TextButton(
            key: const Key('friend-remove-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref.read(friendsRepositoryProvider).remove(friend.id);
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final friend = ref.watch(friendByIdProvider(widget.friendId));
    if (friend == null) {
      return const Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: KSpace.md),
              KScreenHeader(title: 'Friends'),
              Expanded(
                child: KEmptyState(
                  icon: KIcons.users,
                  title: 'Not on your friends list',
                  hint:
                      'They may have been removed. Add them again from '
                      'Friends.',
                ),
              ),
            ],
          ),
        ),
      );
    }

    final k = context.k;
    final repository = ref.read(friendsRepositoryProvider);
    final shares = ref.watch(sharesWithProvider(friend.id)).reversed.toList();
    final myPlans = ref.watch(planProgressProvider);
    final notes = ref.watch(friendNotesProvider(friend.id));
    final now = ref.watch(clockProvider)();
    final plans = [for (final id in friend.planIds) ?readingPlanById(id)];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: KSize.maxContentWidth),
            child: ListView(
              padding: const EdgeInsets.only(
                top: KSpace.md,
                bottom: KSize.contentBottomPad,
              ),
              children: [
                KScreenHeader(title: friend.name),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: KSpace.gutter,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          KAvatar(
                            initial: friend.initial,
                            imageUrl: friend.imageUrl,
                            size: KSize.artwork,
                          ),
                          const SizedBox(width: KSpace.xl),
                          Expanded(
                            child: Text(
                              [
                                ?friend.campus,
                                switch (friend.status) {
                                  FriendStatus.friend =>
                                    'Friends since ${DateFormat('MMM yyyy').format(friend.since)}',
                                  FriendStatus.incoming =>
                                    'Wants to be friends',
                                  FriendStatus.outgoing => 'Request sent',
                                },
                              ].join('\n'),
                              style: KharisText.body.copyWith(color: k.muted),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: KSpace.x3),
                      ...switch (friend.status) {
                        FriendStatus.incoming => [
                          KButton(
                            key: const Key('friend-accept'),
                            label: 'Accept',
                            expand: true,
                            onPressed: () => repository.accept(friend.id),
                          ),
                          const SizedBox(height: KSpace.md),
                          KButton(
                            key: const Key('friend-decline'),
                            label: 'Decline',
                            variant: KButtonVariant.outline,
                            expand: true,
                            onPressed: () async {
                              await repository.decline(friend.id);
                              if (context.mounted) context.pop();
                            },
                          ),
                        ],
                        FriendStatus.outgoing => [
                          KButton(
                            key: const Key('friend-cancel'),
                            label: 'Cancel request',
                            variant: KButtonVariant.outline,
                            expand: true,
                            onPressed: () async {
                              await repository.cancel(friend.id);
                              if (context.mounted) context.pop();
                            },
                          ),
                        ],
                        FriendStatus.friend => [
                          FriendTodayCard(friend: friend),
                          if (ref
                                  .watch(friendProgressProvider)
                                  .valueOrNull?[friend.id] !=
                              null)
                            const SizedBox(height: KSpace.x3),
                          KComposer(
                            key: const Key('friend-note'),
                            hint: 'Send ${friend.firstName} encouragement',
                            controller: _note,
                            onSend: _sendNote,
                          ),
                          const SizedBox(height: KSpace.md),
                          KButton(
                            key: const Key('friend-invite-plan'),
                            label: 'Invite to a plan',
                            icon: KIcons.bookOpen,
                            variant: KButtonVariant.tonal,
                            expand: true,
                            onPressed: _invite,
                          ),
                          if (plans.isNotEmpty) ...[
                            const SizedBox(height: KSpace.section),
                            const KSectionHeader(title: 'Plans & challenges'),
                            FriendPlansList(
                              plans: [
                                for (final p in plans) (p, [friend]),
                              ],
                            ),
                          ],
                          if (notes.isNotEmpty) ...[
                            const SizedBox(height: KSpace.section),
                            KSectionHeader(
                              title: '${friend.firstName}\u2019s notes',
                            ),
                            FriendNotesFeed(notes: notes, showWho: false),
                          ],
                          const SizedBox(height: KSpace.section),
                          const KSectionHeader(title: 'Shared'),
                          if (shares.isEmpty)
                            Text(
                              'Nothing yet. Send a verse from the Bible, a '
                              'message from the player, or invite '
                              '${friend.firstName} to a plan.',
                              key: const Key('friend-shared-empty'),
                              style: KharisText.body.copyWith(color: k.muted),
                            )
                          else
                            for (final (i, s) in shares.indexed) ...[
                              if (i > 0) const SizedBox(height: KSpace.md),
                              ShareCard(
                                key: Key('friend-share-${s.id}'),
                                share: s,
                                senderName: s.fromMe ? 'You' : friend.firstName,
                                when: friendsTimeLabel(s.sentAt, now),
                                onOpen: () => openShare(context, s),
                                onLike: s.fromMe
                                    ? null
                                    : (liked) => repository.setLiked(
                                        s.id,
                                        liked: liked,
                                      ),
                                onPlan:
                                    s.target != null &&
                                    myPlans.containsKey(s.target),
                                onJoinPlan:
                                    s.target == null ||
                                        readingPlanById(s.target!) == null
                                    ? null
                                    : () {
                                        ref
                                            .read(
                                              planProgressRepositoryProvider,
                                            )
                                            .start(s.target!);
                                        openShare(context, s);
                                      },
                              ),
                            ],
                          const SizedBox(height: KSpace.section),
                          KButton(
                            key: const Key('friend-remove'),
                            label: 'Remove friend',
                            variant: KButtonVariant.text,
                            expand: true,
                            onPressed: () => _remove(friend),
                          ),
                        ],
                      },
                    ],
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

/// Every plan, to pick one to invite a friend to.
class _PlanPicker extends StatelessWidget {
  const _PlanPicker();

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: KListGroup(
        children: [
          for (final p in kReadingPlans)
            KListRow(
              key: Key('invite-plan-${p.id}'),
              title: p.title,
              meta: [
                if (p.kind == PlanKind.challenge) 'Challenge',
                '${p.length} days',
              ].join(' · '),
              leading: const KIconTile(KIcons.bookOpen),
              showChevron: true,
              onTap: () => Navigator.of(context).pop(p),
            ),
        ],
      ),
    );
  }
}
