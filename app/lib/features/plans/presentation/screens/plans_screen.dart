import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/features/bible/presentation/bible_routes.dart';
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
                      const SizedBox(height: KSpace.x3),
                      _PlansHero(current: active.firstOrNull, onOpen: open),
                      if (active.isNotEmpty) ...[
                        const SizedBox(height: KSpace.section),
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

/// The top of Plans, on ink. On a plan: a ring of how far through it the
/// member is, today's reading and Read. Otherwise: an invitation, with how
/// many plans and challenges there are to start.
class _PlansHero extends StatelessWidget {
  const _PlansHero({required this.current, required this.onOpen});

  final ActivePlan? current;
  final ValueChanged<ReadingPlan> onOpen;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final current = this.current;
    final faint = k.onInk.withValues(alpha: 0.72);

    if (current == null) {
      final challenges = kReadingPlans
          .where((p) => p.kind == PlanKind.challenge)
          .length;
      return KInkPanel(
        key: const Key('plans-hero'),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'ONE DAY AT A TIME',
                    style: KharisText.small.copyWith(color: k.highlightLight),
                  ),
                  const SizedBox(height: KSpace.sm),
                  Text(
                    'Build a daily rhythm in the Word',
                    style: KharisText.section.copyWith(color: k.onInk),
                  ),
                  const SizedBox(height: KSpace.sm),
                  Text(
                    '${kReadingPlans.length - challenges} plans \u00b7 '
                    '$challenges challenges to start today',
                    style: KharisText.meta.copyWith(color: faint),
                  ),
                ],
              ),
            ),
            const SizedBox(width: KSpace.xl),
            KProgressRing(
              value: 0.08,
              color: k.highlight,
              track: k.onInk.withValues(alpha: 0.14),
              child: KIcon(KIcons.bookOpen, color: k.onInk),
            ),
          ],
        ),
      );
    }

    final plan = current.plan;
    final day = current.nextDay;
    return KInkPanel(
      key: const Key('plans-hero'),
      onTap: () => onOpen(plan),
      semanticLabel:
          '${plan.title}. Day ${day + 1} of ${plan.length}. '
          'Today: ${plan.dayLabel(day)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              KProgressRing(
                value: current.fraction,
                color: k.highlight,
                track: k.onInk.withValues(alpha: 0.14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${(current.fraction * 100).round()}%',
                      textScaler: TextScaler.noScaling,
                      style: KharisText.title.copyWith(color: k.onInk),
                    ),
                    Text(
                      'read',
                      textScaler: TextScaler.noScaling,
                      style: KharisText.small.copyWith(color: faint),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: KSpace.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'DAY ${day + 1} OF ${plan.length}',
                      style: KharisText.small.copyWith(color: k.highlightLight),
                    ),
                    const SizedBox(height: KSpace.xs),
                    Text(
                      plan.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: KharisText.title.copyWith(color: k.onInk),
                    ),
                    const SizedBox(height: KSpace.xs),
                    Text(
                      'Today: ${plan.dayLabel(day)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KharisText.meta.copyWith(color: faint),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: KSpace.x3),
          KButton(
            key: const Key('plans-hero-read'),
            label: 'Read today\u2019s chapters',
            icon: KIcons.bookOpen,
            expand: true,
            onPressed: () =>
                unawaited(context.push(bibleReaderPath(plan.days[day].first))),
          ),
        ],
      ),
    );
  }
}
