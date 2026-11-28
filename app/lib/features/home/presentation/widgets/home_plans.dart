import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/features/plans/data/reading_plans.dart';
import 'package:kharis_app/features/plans/presentation/plan_routes.dart';
import 'package:kharis_app/features/plans/presentation/widgets/plan_row.dart';
import 'package:kharis_app/features/plans/providers/plan_providers.dart';
import 'package:kharis_app/ui/components/components.dart';

/// How many plans Home lists.
const int _shown = 3;

/// "Bible plans & challenges": the plans the member is on, with the day
/// they are up to; before they start any, a challenge and a plan to begin.
/// See all opens Plans & challenges.
class HomePlans extends ConsumerWidget {
  const HomePlans({super.key, this.padding = EdgeInsets.zero});

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(activePlansProvider).take(_shown).toList();
    final suggested = active.isNotEmpty
        ? const <ReadingPlan>[]
        : [
            ?kReadingPlans
                .where((p) => p.kind == PlanKind.challenge)
                .firstOrNull,
            ?kReadingPlans.where((p) => p.kind == PlanKind.plan).firstOrNull,
          ];
    void open(ReadingPlan plan) =>
        unawaited(context.push(planDetailPath(plan.id)));

    return Padding(
      key: const Key('home-plans'),
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          KSectionHeader(
            title: 'Bible plans & challenges',
            actionLabel: 'See all',
            onAction: () => unawaited(context.push(kPlansPath)),
          ),
          PlanRowList(
            rows: [
              for (final a in active)
                PlanRow(
                  key: Key('home-plan-${a.plan.id}'),
                  plan: a.plan,
                  active: a,
                  onTap: () => open(a.plan),
                ),
              for (final p in suggested)
                PlanRow(
                  key: Key('home-plan-${p.id}'),
                  plan: p,
                  onTap: () => open(p),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
