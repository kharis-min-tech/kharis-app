import 'package:flutter/material.dart';

import 'package:kharis_app/ui/components/components.dart';

import '../../data/reading_plans.dart';
import '../../providers/plan_providers.dart';

/// One plan as a row: a box with the day the member is on (or the plan's
/// length before they start), the title, what is next, a progress bar
/// once started, and a chevron. Challenges take the highlight colour,
/// plans the primary.
class PlanRow extends StatelessWidget {
  const PlanRow({
    super.key,
    required this.plan,
    required this.onTap,
    this.active,
  });

  final ReadingPlan plan;

  /// The member's progress; null for a plan they have not started.
  final ActivePlan? active;
  final VoidCallback onTap;

  static const double _box = 52;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final challenge = plan.kind == PlanKind.challenge;
    final tint = challenge ? k.highlightTint : k.primaryTint;
    final ink = challenge ? k.highlightText : k.primaryText;
    final fill = challenge ? k.highlight : k.primary;
    final active = this.active;

    final String number;
    final String under;
    final String meta;
    if (active == null) {
      number = '${plan.length}';
      under = 'days';
      meta = challenge ? 'Challenge · ${plan.summary}' : plan.summary;
    } else {
      final day = active.nextDay;
      number = '${day + 1}';
      under = 'of ${plan.length}';
      final next = plan.dayLabel(day);
      meta = challenge ? 'Challenge · Today: $next' : 'Next: $next';
    }

    return Semantics(
      button: true,
      label: [
        plan.title,
        if (active == null)
          '${plan.length} days'
        else
          'Day ${active.nextDay + 1} of ${plan.length}',
        meta,
      ].join('. '),
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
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
                      number,
                      textScaler: TextScaler.noScaling,
                      style: KharisText.section.copyWith(color: ink, height: 1),
                    ),
                    Text(
                      under,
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
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      plan.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: KharisText.itemTitle.copyWith(color: k.text),
                    ),
                    const SizedBox(height: KSpace.xxs),
                    Text(
                      meta,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: KharisText.caption.copyWith(color: k.muted),
                    ),
                    if (active != null) ...[
                      const SizedBox(height: KSpace.sm),
                      KProgressBar(value: active.fraction, color: fill),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: KSpace.xl),
              KIcon(KIcons.chevronRight, size: KSize.iconMd, color: k.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// [rows] one under another with a line between them.
class PlanRowList extends StatelessWidget {
  const PlanRowList({super.key, required this.rows});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, row) in rows.indexed) ...[
          if (i > 0) Divider(height: 1, thickness: 1, color: context.k.line),
          row,
        ],
      ],
    );
  }
}
