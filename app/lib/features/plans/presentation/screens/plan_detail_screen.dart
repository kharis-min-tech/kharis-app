import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/features/bible/presentation/bible_routes.dart';
import 'package:kharis_app/features/friends/data/friend_models.dart';
import 'package:kharis_app/features/friends/presentation/friend_routes.dart';
import 'package:kharis_app/features/friends/presentation/widgets/send_to_friends_sheet.dart';
import 'package:kharis_app/features/friends/providers/friends_providers.dart';
import 'package:kharis_app/ui/components/components.dart';

import '../../data/reading_plans.dart';
import '../../providers/plan_providers.dart';

/// One plan (`/bible/plans/:id`): what it covers, where the member is, and
/// every day's reading. A day opens in the reader; its tick marks it read.
class PlanDetailScreen extends ConsumerWidget {
  const PlanDetailScreen({super.key, required this.planId});

  final String planId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = context.k;
    final plan = readingPlanById(planId);
    if (plan == null) {
      return const Scaffold(
        body: SafeArea(
          child: KEmptyState(
            icon: KIcons.bible,
            title: 'Plan not found',
            hint: 'It may have been removed. Choose another from Plans.',
          ),
        ),
      );
    }

    final repository = ref.read(planProgressRepositoryProvider);
    final progress = ref.watch(planProgressProvider)[plan.id];
    final next = progress?.nextDay(plan.length);
    final finished = next != null && next >= plan.length;
    final friendsOn = ref.watch(friendsEnabledProvider)
        ? ref.watch(friendsOnPlanProvider(plan.id))
        : null;
    void read(int day) =>
        unawaited(context.push(bibleReaderPath(plan.days[day].first)));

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
                KScreenHeader(title: plan.title),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: KSpace.gutter,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        [
                          if (plan.kind == PlanKind.challenge) 'Challenge',
                          '${plan.length} days',
                          plan.summary,
                        ].join(' · '),
                        style: KharisText.body.copyWith(color: k.muted),
                      ),
                      const SizedBox(height: KSpace.x3),
                      if (progress == null)
                        KButton(
                          key: const Key('plan-start'),
                          label: plan.kind == PlanKind.challenge
                              ? 'Join the challenge'
                              : 'Start plan',
                          size: KButtonSize.cta,
                          expand: true,
                          onPressed: () => repository.start(plan.id),
                        )
                      else if (finished)
                        Text(
                          'Plan finished. Well done.',
                          key: const Key('plan-finished'),
                          style: KharisText.title.copyWith(
                            color: k.primaryText,
                          ),
                        )
                      else ...[
                        Text(
                          'Day ${next! + 1} of ${plan.length}',
                          style: KharisText.title.copyWith(color: k.text),
                        ),
                        const SizedBox(height: KSpace.sm),
                        KProgressBar(
                          value: progress.fraction(plan.length),
                          semanticLabel: 'Read',
                        ),
                        const SizedBox(height: KSpace.x3),
                        KButton(
                          key: const Key('plan-read-next'),
                          label: 'Read ${plan.dayLabel(next)}',
                          size: KButtonSize.cta,
                          expand: true,
                          onPressed: () => read(next),
                        ),
                        const SizedBox(height: KSpace.md),
                        KButton(
                          key: const Key('plan-mark-next'),
                          label: 'Mark day ${next + 1} read',
                          variant: KButtonVariant.outline,
                          expand: true,
                          onPressed: () =>
                              repository.setDayRead(plan.id, next, read: true),
                        ),
                      ],
                      if (friendsOn != null) ...[
                        const SizedBox(height: KSpace.section),
                        const KSectionHeader(title: 'Read with friends'),
                        if (friendsOn.isNotEmpty) ...[
                          KListGroup(
                            key: const Key('plan-friends'),
                            children: [
                              for (final f in friendsOn)
                                KListRow(
                                  key: Key('plan-friend-${f.id}'),
                                  title: f.name,
                                  meta: 'On this plan',
                                  leading: KAvatar(
                                    initial: f.initial,
                                    imageUrl: f.imageUrl,
                                  ),
                                  showChevron: true,
                                  onTap: () =>
                                      unawaited(context.push(friendPath(f.id))),
                                ),
                            ],
                          ),
                          const SizedBox(height: KSpace.md),
                        ],
                        KButton(
                          key: const Key('plan-invite-friends'),
                          label: 'Invite friends',
                          icon: KIcons.users,
                          variant: KButtonVariant.tonal,
                          expand: true,
                          onPressed: () => showSendToFriendsSheet(
                            context,
                            draft: ShareDraft.plan(
                              planId: plan.id,
                              title: plan.title,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: KSpace.section),
                      const KSectionHeader(title: 'Days'),
                      KListGroup(
                        children: [
                          for (var day = 0; day < plan.length; day++)
                            _DayRow(
                              key: Key('plan-day-$day'),
                              day: day,
                              label: plan.dayLabel(day),
                              read: progress?.done.contains(day) ?? false,
                              onOpen: () => read(day),
                              onToggle: (value) => repository.setDayRead(
                                plan.id,
                                day,
                                read: value,
                              ),
                            ),
                        ],
                      ),
                      if (progress != null) ...[
                        const SizedBox(height: KSpace.section),
                        KButton(
                          key: const Key('plan-leave'),
                          label: plan.kind == PlanKind.challenge
                              ? 'Leave the challenge'
                              : 'Stop this plan',
                          variant: KButtonVariant.outline,
                          expand: true,
                          onPressed: () {
                            repository.leave(plan.id);
                            context.pop();
                          },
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

/// "Day 8 · John 8": opens the reading; the tick at the end marks it.
class _DayRow extends StatelessWidget {
  const _DayRow({
    super.key,
    required this.day,
    required this.label,
    required this.read,
    required this.onOpen,
    required this.onToggle,
  });

  final int day;
  final String label;
  final bool read;
  final VoidCallback onOpen;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return KListRow(
      title: 'Day ${day + 1}',
      meta: label,
      onTap: onOpen,
      trailing: KIconButton(
        key: Key('plan-day-$day-tick'),
        icon: read ? KIcons.check : KIcons.plus,
        label: read
            ? 'Day ${day + 1} read. Mark as not read'
            : 'Mark day ${day + 1} read',
        color: read ? k.primaryText : k.muted,
        onPressed: () => onToggle(!read),
      ),
    );
  }
}
