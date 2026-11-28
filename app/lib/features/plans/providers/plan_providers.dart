import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/shared/providers/clock_provider.dart';

import '../data/plan_progress_repository.dart';
import '../data/reading_plans.dart';

/// Started plans and the days read, on this device.
final planProgressRepositoryProvider = Provider<PlanProgressRepository>((ref) {
  return PlanProgressRepository(
    ref.watch(cacheServiceProvider),
    clock: ref.watch(clockProvider),
  );
});

/// Every started plan's progress, by plan id; rebuilt on each change.
final planProgressProvider = Provider<Map<String, PlanProgress>>((ref) {
  final repository = ref.watch(planProgressRepositoryProvider);
  void changed() => ref.invalidateSelf();
  repository.changes.addListener(changed);
  ref.onDispose(() => repository.changes.removeListener(changed));
  return repository.all;
});

/// A started plan with how far the member is through it.
@immutable
class ActivePlan {
  const ActivePlan(this.plan, this.progress);

  final ReadingPlan plan;
  final PlanProgress progress;

  /// The first unread day, from 0; [ReadingPlan.length] once finished.
  int get nextDay => progress.nextDay(plan.length);

  bool get finished => nextDay >= plan.length;
  double get fraction => progress.fraction(plan.length);
}

/// The plans the member is on and has not finished, most recently started
/// first.
final activePlansProvider = Provider<List<ActivePlan>>((ref) {
  final progress = ref.watch(planProgressProvider);
  final active = [
    for (final MapEntry(:key, :value) in progress.entries)
      if (readingPlanById(key) case final plan?) ActivePlan(plan, value),
  ]..removeWhere((p) => p.finished);
  return active
    ..sort((a, b) => b.progress.started.compareTo(a.progress.started));
});
