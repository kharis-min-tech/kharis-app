import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/ui/components/components.dart';

import '../../data/reading_plans.dart';
import '../../providers/plan_providers.dart';
import '../plan_routes.dart';
import '../widgets/plan_row.dart';

/// Plans & challenges (`/bible/plans`): the plans the member is on, then
/// the challenges and the plans they can start.
class PlansScreen extends ConsumerWidget {
  const PlansScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(activePlansProvider);
    final onIds = {for (final a in active) a.plan.id};
    final challenges = [
      for (final p in kReadingPlans)
        if (p.kind == PlanKind.challenge && !onIds.contains(p.id)) p,
    ];
    final plans = [
      for (final p in kReadingPlans)
        if (p.kind == PlanKind.plan && !onIds.contains(p.id)) p,
    ];
    void open(ReadingPlan plan) =>
        unawaited(context.push(planDetailPath(plan.id)));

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
                const KScreenHeader(title: 'Plans & challenges'),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: KSpace.gutter,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (active.isNotEmpty) ...[
                        const SizedBox(height: KSpace.x3),
                        const KSectionHeader(title: 'Continue your plans'),
                        KCard(
                          key: const Key('plans-active'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: KSpace.x3,
                          ),
                          child: PlanRowList(
                            rows: [
                              for (final a in active)
                                PlanRow(
                                  key: Key('plans-active-${a.plan.id}'),
                                  plan: a.plan,
                                  active: a,
                                  onTap: () => open(a.plan),
                                ),
                            ],
                          ),
                        ),
                      ],
                      if (challenges.isNotEmpty) ...[
                        const SizedBox(height: KSpace.section),
                        const KSectionHeader(title: 'Bible challenges'),
                        for (final (i, c) in challenges.indexed) ...[
                          if (i > 0) const SizedBox(height: KSpace.md),
                          _ChallengeCard(
                            key: Key('plans-challenge-${c.id}'),
                            plan: c,
                            onJoin: () {
                              ref
                                  .read(planProgressRepositoryProvider)
                                  .start(c.id);
                              open(c);
                            },
                            onTap: () => open(c),
                          ),
                        ],
                      ],
                      if (plans.isNotEmpty) ...[
                        const SizedBox(height: KSpace.section),
                        const KSectionHeader(title: 'Start a plan'),
                        KCard(
                          key: const Key('plans-browse'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: KSpace.x3,
                          ),
                          child: PlanRowList(
                            rows: [
                              for (final p in plans)
                                PlanRow(
                                  key: Key('plans-browse-${p.id}'),
                                  plan: p,
                                  onTap: () => open(p),
                                ),
                            ],
                          ),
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

/// A challenge on ink: how many days, the title, what it covers and Join.
class _ChallengeCard extends StatelessWidget {
  const _ChallengeCard({
    super.key,
    required this.plan,
    required this.onJoin,
    required this.onTap,
  });

  final ReadingPlan plan;
  final VoidCallback onJoin;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    const radius = BorderRadius.all(Radius.circular(KRadius.card));

    return Material(
      color: k.ink,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(KSpace.x3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'CHALLENGE · ${plan.length} DAYS',
                      style: KharisText.small.copyWith(color: k.highlightLight),
                    ),
                    const SizedBox(height: KSpace.sm),
                    Text(
                      plan.title,
                      style: KharisText.title.copyWith(color: k.onInk),
                    ),
                    const SizedBox(height: KSpace.xs),
                    Text(
                      plan.summary,
                      style: KharisText.meta.copyWith(
                        color: k.onInk.withValues(alpha: 0.8),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: KSpace.xl),
              KButton(
                key: Key('plans-join-${plan.id}'),
                label: 'Join',
                onPressed: onJoin,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
