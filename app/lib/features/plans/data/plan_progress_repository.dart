import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:kharis_app/core/services/cache_service.dart';

/// How far the member is through one plan they started.
@immutable
class PlanProgress {
  const PlanProgress({required this.started, this.done = const {}});

  /// When the member started the plan.
  final DateTime started;

  /// The days read, counted from 0.
  final Set<int> done;

  /// The first day not yet read, or [length] when every day is.
  int nextDay(int length) {
    for (var d = 0; d < length; d++) {
      if (!done.contains(d)) return d;
    }
    return length;
  }

  /// How much of a [length]-day plan is read, from 0 to 1.
  double fraction(int length) =>
      length == 0 ? 0 : done.where((d) => d < length).length / length;

  @override
  bool operator ==(Object other) =>
      other is PlanProgress &&
      other.started == started &&
      setEquals(other.done, done);

  @override
  int get hashCode => Object.hash(started, Object.hashAllUnordered(done));
}

/// The plans the member has started and the days they have read, kept on
/// this device.
class PlanProgressRepository {
  PlanProgressRepository(this._cache, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final CacheService _cache;
  final DateTime Function() _clock;

  /// Preference key of the progress, a JSON object keyed by plan id.
  static const String key = 'plan_progress';

  /// Bumped whenever a plan is started, left or a day marked.
  final ValueNotifier<int> changes = ValueNotifier(0);

  Map<String, PlanProgress>? _progress;

  /// Every started plan's progress, by plan id.
  Map<String, PlanProgress> get all => Map.unmodifiable(_load());

  /// Starts [planId]. Starting a plan already started changes nothing.
  void start(String planId) {
    final progress = _load();
    if (progress.containsKey(planId)) return;
    progress[planId] = PlanProgress(started: _clock());
    _save();
  }

  /// Leaves [planId], forgetting the days read.
  void leave(String planId) {
    if (_load().remove(planId) == null) return;
    _save();
  }

  /// Marks day [day] of [planId] read, or not. Starts the plan if needed.
  void setDayRead(String planId, int day, {required bool read}) {
    final progress = _load();
    final current = progress[planId] ?? PlanProgress(started: _clock());
    final done = {...current.done};
    if (!(read ? done.add(day) : done.remove(day)) &&
        progress.containsKey(planId)) {
      return;
    }
    progress[planId] = PlanProgress(started: current.started, done: done);
    _save();
  }

  Map<String, PlanProgress> _load() => _progress ??= _decode();

  Map<String, PlanProgress> _decode() {
    final raw = _cache.getPreference<Object?>(key, null);
    if (raw is! String) return {};
    try {
      final json = jsonDecode(raw);
      if (json is! Map<String, dynamic>) return {};
      return {
        for (final MapEntry(:key, :value) in json.entries)
          if (value case {'started': final String s, 'done': final List d})
            if (DateTime.tryParse(s) case final started?)
              key: PlanProgress(
                started: started,
                done: {...d.whereType<int>()},
              ),
      };
    } on FormatException {
      return {};
    }
  }

  void _save() {
    _cache.cachePreference(
      key,
      jsonEncode({
        for (final MapEntry(:key, :value) in _load().entries)
          key: {
            'started': value.started.toIso8601String(),
            'done': value.done.toList()..sort(),
          },
      }),
    );
    changes.value++;
  }
}
