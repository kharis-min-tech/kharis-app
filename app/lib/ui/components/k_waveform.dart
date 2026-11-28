import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../theme/kharis_theme.dart';

const int _bars = 30;
const double _barWidth = 3;
const double _gap = 2;
const double _minBar = 4;
const double _maxBar = 21;

/// How far through a recording, drawn as a row of soundwave bars: the
/// listened part in primary, the rest in line. [seed] varies the shape so
/// rows next to each other don't look the same.
class KWaveformProgress extends StatelessWidget {
  const KWaveformProgress({
    super.key,
    required this.value,
    this.seed = 0,
    this.semanticLabel,
  });

  /// From 0 to 1. Values outside that range are clamped.
  final double value;
  final int seed;

  /// Read with the percentage. Leave null when the text beside it already
  /// says how far along it is.
  final String? semanticLabel;

  /// Height of bar [i], the same for a given [seed] on every build.
  static double barHeight(int i, int seed) =>
      _minBar +
      ((math.sin((i + seed) * 1.3) * math.cos(i * 0.4)).abs() *
              (_maxBar - _minBar))
          .roundToDouble();

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final progress = value.clamp(0.0, 1.0);

    final wave = SizedBox(
      height: _maxBar,
      child: ClipRect(
        child: OverflowBox(
          alignment: AlignmentDirectional.centerStart,
          maxWidth: double.infinity,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < _bars; i++) ...[
                if (i > 0) const SizedBox(width: _gap),
                Container(
                  width: _barWidth,
                  height: barHeight(i, seed),
                  decoration: BoxDecoration(
                    color: i / _bars < progress ? k.primary : k.line,
                    borderRadius: const BorderRadius.all(Radius.circular(2)),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    if (semanticLabel == null) return ExcludeSemantics(child: wave);
    return Semantics(
      label: semanticLabel,
      value: '${(progress * 100).round()}%',
      child: wave,
    );
  }
}
