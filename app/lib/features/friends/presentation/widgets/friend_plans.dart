import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/features/plans/data/plan_progress_repository.dart';
import 'package:kharis_app/features/plans/data/reading_plans.dart';
import 'package:kharis_app/features/plans/presentation/plan_routes.dart';
import 'package:kharis_app/features/plans/providers/plan_providers.dart';
import 'package:kharis_app/ui/components/components.dart';

import '../../data/friend_models.dart';

/// "Ade", "Ade and Esther", "Ade, Esther and 2 others".
String friendNames(List<Friend> friends) {
  final names = [for (final f in friends) f.firstName];
  return switch (names.length) {
    0 => '',
    1 => names.single,
    2 => '${names[0]} and ${names[1]}',
    3 => '${names[0]}, ${names[1]} and ${names[2]}',
    _ => '${names[0]}, ${names[1]} and ${names.length - 2} others',
  };
}

/// The plans and challenges in [plans], challenges first, each with the
/// friends on it, whether the member is too, and Join when they are not.
class FriendPlansList extends ConsumerWidget {
  const FriendPlansList({super.key, required this.plans});

  /// Each plan with the friends on it.
  final List<(ReadingPlan, List<Friend>)> plans;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = ref.watch(planProgressProvider);
    final sorted = [...plans]
      ..sort((a, b) {
        if (a.$1.kind != b.$1.kind) {
          return a.$1.kind == PlanKind.challenge ? -1 : 1;
        }
        return b.$2.length.compareTo(a.$2.length);
      });

    return KCard(
      key: const Key('friends-plans'),
      padding: const EdgeInsets.symmetric(horizontal: KSpace.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, (plan, friends)) in sorted.indexed) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: context.k.line),
            _FriendPlanRow(
              key: Key('friends-plan-${plan.id}'),
              plan: plan,
              friends: friends,
              progress: mine[plan.id],
              onJoin: () {
                ref.read(planProgressRepositoryProvider).start(plan.id);
                unawaited(context.push(planDetailPath(plan.id)));
              },
              onOpen: () => unawaited(context.push(planDetailPath(plan.id))),
            ),
          ],
        ],
      ),
    );
  }
}

/// A box with the plan's length (or the member's day), the title, who is on
/// it, the member's progress when they are too, and Join when not.
class _FriendPlanRow extends StatelessWidget {
  const _FriendPlanRow({
    super.key,
    required this.plan,
    required this.friends,
    required this.progress,
    required this.onJoin,
    required this.onOpen,
  });

  final ReadingPlan plan;
  final List<Friend> friends;
  final PlanProgress? progress;
  final VoidCallback onJoin;
  final VoidCallback onOpen;

  static const double _box = 52;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final challenge = plan.kind == PlanKind.challenge;
    final tint = challenge ? k.highlightTint : k.primaryTint;
    final ink = challenge ? k.highlightText : k.primaryText;
    final fill = challenge ? k.highlight : k.primary;
    final progress = this.progress;
    final day = progress?.nextDay(plan.length);
    final on = friends.length == 1 ? 'is on this' : 'are on this';

    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: KSpace.xl),
        child: Row(
          children: [
            Container(
              width: _box,
              height: _box,
              decoration: BoxDecoration(
                color: tint,
                borderRadius: const BorderRadius.all(
                  Radius.circular(KRadius.tile),
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    day == null ? '${plan.length}' : '${day + 1}',
                    textScaler: TextScaler.noScaling,
                    style: KharisText.section.copyWith(color: ink, height: 1),
                  ),
                  Text(
                    day == null ? 'days' : 'of ${plan.length}',
                    textScaler: TextScaler.noScaling,
                    style: KharisText.small.copyWith(color: k.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: KSpace.xl),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (challenge)
                    Text(
                      'CHALLENGE',
                      style: KharisText.small.copyWith(color: ink),
                    ),
                  Text(
                    plan.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: KharisText.itemTitle.copyWith(color: k.text),
                  ),
                  const SizedBox(height: KSpace.xxs),
                  Text(
                    progress == null
                        ? '${friendNames(friends)} $on'
                        : '${friendNames(friends)} and you',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: KharisText.caption.copyWith(color: k.muted),
                  ),
                  if (progress != null) ...[
                    const SizedBox(height: KSpace.sm),
                    KProgressBar(
                      value: progress.fraction(plan.length),
                      color: fill,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: KSpace.md),
            if (progress == null)
              KButton(
                key: Key('friends-plan-join-${plan.id}'),
                label: 'Join',
                variant: KButtonVariant.tonal,
                onPressed: onJoin,
              )
            else
              KIcon(KIcons.chevronRight, size: KSize.iconMd, color: k.muted),
          ],
        ),
      ),
    );
  }
}
