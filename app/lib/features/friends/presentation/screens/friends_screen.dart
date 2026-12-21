import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/features/plans/data/reading_plans.dart';
import 'package:kharis_app/features/plans/presentation/plan_routes.dart';
import 'package:kharis_app/shared/providers/clock_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import '../../data/friend_models.dart';
import '../../providers/friends_providers.dart';
import '../friend_routes.dart';
import '../widgets/add_friend_sheet.dart';
import '../widgets/friend_notes.dart';
import '../widgets/friend_plans.dart';

/// Friends (`/friends`): requests waiting for an answer, friends, what they
/// have been reading, and requests the member sent. [inviteCode] (from an
/// invite link) opens Add friends with it filled in.
class FriendsScreen extends ConsumerStatefulWidget {
  const FriendsScreen({super.key, this.inviteCode});

  final String? inviteCode;

  @override
  ConsumerState<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends ConsumerState<FriendsScreen> {
  @override
  void initState() {
    super.initState();
    final code = widget.inviteCode;
    if (code != null && code.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(showAddFriendSheet(context, code: code));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final repository = ref.read(friendsRepositoryProvider);
    final incoming = ref.watch(incomingRequestsProvider);
    final friends = ref.watch(friendsProvider);
    final outgoing = ref.watch(outgoingRequestsProvider);
    final activity = ref.watch(friendActivityProvider);
    final notes = ref.watch(friendNotesProvider(null));
    final plans = ref.watch(friendsPlansProvider);
    final now = ref.watch(clockProvider)();
    final byId = {for (final f in friends) f.id: f};
    void open(Friend f) => unawaited(context.push(friendPath(f.id)));
    void add() => unawaited(showAddFriendSheet(context));

    final empty = incoming.isEmpty && friends.isEmpty && outgoing.isEmpty;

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
                KScreenHeader(
                  title: 'Friends',
                  actions: [
                    KIconButton(
                      key: const Key('friends-add'),
                      icon: KIcons.plus,
                      label: 'Add friends',
                      variant: KIconButtonVariant.filled,
                      onPressed: add,
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: KSpace.gutter,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (empty) ...[
                        const SizedBox(height: KSpace.section),
                        KEmptyState(
                          key: const Key('friends-empty'),
                          icon: KIcons.users,
                          title: 'Read the Bible with friends',
                          hint:
                              'Add friends to see the plans they are on, '
                              'invite them to read with you and send each '
                              'other verses and messages.',
                          action: KButton(
                            key: const Key('friends-empty-add'),
                            label: 'Add friends',
                            icon: KIcons.plus,
                            onPressed: add,
                          ),
                        ),
                      ],
                      if (incoming.isNotEmpty) ...[
                        const SizedBox(height: KSpace.x3),
                        const KSectionHeader(title: 'Friend requests'),
                        KListGroup(
                          key: const Key('friends-requests'),
                          children: [
                            for (final f in incoming)
                              _RequestRow(
                                key: Key('friends-request-${f.id}'),
                                friend: f,
                                onAccept: () => repository.accept(f.id),
                                onDecline: () => repository.decline(f.id),
                              ),
                          ],
                        ),
                      ],
                      if (friends.isNotEmpty) ...[
                        const SizedBox(height: KSpace.section),
                        KSectionHeader(
                          title: friends.length == 1
                              ? '1 friend'
                              : '${friends.length} friends',
                        ),
                        KListGroup(
                          key: const Key('friends-list'),
                          children: [
                            for (final f in friends)
                              _FriendRow(
                                key: Key('friends-row-${f.id}'),
                                friend: f,
                                onTap: () => open(f),
                              ),
                          ],
                        ),
                      ],
                      if (plans.isNotEmpty) ...[
                        const SizedBox(height: KSpace.section),
                        KSectionHeader(
                          title: 'Plans & challenges',
                          actionLabel: 'See all',
                          onAction: () => unawaited(context.push(kPlansPath)),
                        ),
                        FriendPlansList(plans: plans),
                      ],
                      if (notes.isNotEmpty) ...[
                        const SizedBox(height: KSpace.section),
                        const KSectionHeader(title: 'Notes from friends'),
                      ],
                    ],
                  ),
                ),
                if (notes.isNotEmpty) FriendNotesStrip(notes: notes),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: KSpace.gutter,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (activity.isNotEmpty) ...[
                        const SizedBox(height: KSpace.section),
                        const KSectionHeader(title: 'What friends are reading'),
                        KListGroup(
                          key: const Key('friends-activity'),
                          children: [
                            for (final (i, a) in activity.take(10).indexed)
                              KListRow(
                                key: Key('friends-activity-$i'),
                                title: activitySentence(a, byId[a.friendId]!),
                                meta: friendsTimeLabel(a.at, now),
                                leading: KAvatar(
                                  initial: byId[a.friendId]!.initial,
                                ),
                                showChevron: readingPlanById(a.planId) != null,
                                onTap: readingPlanById(a.planId) == null
                                    ? null
                                    : () => unawaited(
                                        context.push(planDetailPath(a.planId)),
                                      ),
                              ),
                          ],
                        ),
                      ],
                      if (outgoing.isNotEmpty) ...[
                        const SizedBox(height: KSpace.section),
                        const KSectionHeader(title: 'Sent requests'),
                        KListGroup(
                          key: const Key('friends-sent'),
                          children: [
                            for (final f in outgoing)
                              KListRow(
                                key: Key('friends-sent-${f.id}'),
                                title: f.name,
                                meta: 'Waiting for them to accept',
                                leading: KAvatar(initial: f.initial),
                                trailing: KButton(
                                  key: Key('friends-cancel-${f.id}'),
                                  label: 'Cancel',
                                  variant: KButtonVariant.text,
                                  onPressed: () => repository.cancel(f.id),
                                ),
                              ),
                          ],
                        ),
                      ],
                      if (!empty) ...[
                        const SizedBox(height: KSpace.section),
                        KButton(
                          key: const Key('friends-invite'),
                          label: 'Add friends',
                          icon: KIcons.plus,
                          variant: KButtonVariant.outline,
                          expand: true,
                          onPressed: add,
                        ),
                      ],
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

/// A request: who it is from, Accept and Decline.
class _RequestRow extends StatelessWidget {
  const _RequestRow({
    super.key,
    required this.friend,
    required this.onAccept,
    required this.onDecline,
  });

  final Friend friend;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Padding(
      padding: const EdgeInsets.all(KSpace.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              KAvatar(initial: friend.initial),
              const SizedBox(width: KSpace.xl),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      friend.name,
                      style: KharisText.itemTitle.copyWith(color: k.text),
                    ),
                    Text(
                      [
                        'Wants to be friends',
                        if (friend.campus != null) friend.campus!,
                      ].join(' · '),
                      style: KharisText.meta.copyWith(color: k.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: KSpace.md),
          Row(
            children: [
              Expanded(
                child: KButton(
                  key: Key('friends-accept-${friend.id}'),
                  label: 'Accept',
                  expand: true,
                  onPressed: onAccept,
                ),
              ),
              const SizedBox(width: KSpace.md),
              Expanded(
                child: KButton(
                  key: Key('friends-decline-${friend.id}'),
                  label: 'Decline',
                  variant: KButtonVariant.outline,
                  expand: true,
                  onPressed: onDecline,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A friend: their name, what they are reading (or their branch) and how
/// many new things they sent.
class _FriendRow extends ConsumerWidget {
  const _FriendRow({super.key, required this.friend, required this.onTap});

  final Friend friend;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unseen = ref.watch(unseenFromProvider(friend.id));
    final plans = [
      for (final id in friend.planIds)
        if (readingPlanById(id) case final plan?) plan.title,
    ];
    return KListRow(
      title: friend.name,
      meta: plans.isNotEmpty ? 'Reading ${plans.join(', ')}' : friend.campus,
      leading: KAvatar(initial: friend.initial),
      trailing: unseen == 0
          ? null
          : KBadge('$unseen new', variant: KBadgeVariant.newItem),
      showChevron: true,
      onTap: onTap,
    );
  }
}
