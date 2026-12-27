import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:kharis_app/ui/components/components.dart';

import '../message_filters.dart';

/// "How long have you got?": one handle on a line that snaps to
/// [kLengthStops], under a bar for how many messages each stop adds. Bars
/// the choice lets through are lit. One handle, not a from and a to: people
/// have an upper limit, and two handles are easily misread.
class LengthLine extends StatelessWidget {
  const LengthLine({
    super.key,
    required this.counts,
    required this.atMost,
    required this.onChanged,
  });

  /// Messages per stop ([FacetCounts.lengths]).
  final List<int> counts;

  /// Minutes; null is any length.
  final int? atMost;
  final ValueChanged<int?> onChanged;

  static const double _barHeight = 48;
  static const double _handle = 24;

  static String _short(int? stop) => switch (stop) {
    null => 'Any',
    60 => '1 h',
    _ => '$stop',
  };

  static String _spoken(int? stop) =>
      stop == null ? 'Any length' : lengthLimitLabel(stop);

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final stops = kLengthStops.length;
    final at = kLengthStops.indexOf(atMost);
    final index = at < 0 ? stops - 1 : at;
    final most = counts.fold(1, math.max);
    const round = BorderRadius.all(Radius.circular(KRadius.xs));

    void go(int to) {
      final next = to.clamp(0, stops - 1);
      if (next == index) return;
      KHaptics.tick();
      onChanged(kLengthStops[next]);
    }

    final bars = SizedBox(
      height: _barHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < stops; i++)
            Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: KSpace.xs),
                // Never quite flat, so an empty stop still reads as one.
                height: math.max(2, _barHeight * counts[i] / most),
                decoration: BoxDecoration(
                  color: i <= index ? k.primary : k.surface2,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(KRadius.xs),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    Widget line(double x) => SizedBox(
      height: KSize.touchMin,
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          Container(
            height: KSize.progress,
            decoration: BoxDecoration(color: k.surface2, borderRadius: round),
          ),
          Container(
            height: KSize.progress,
            width: x,
            decoration: BoxDecoration(color: k.primary, borderRadius: round),
          ),
          AnimatedPositioned(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : KMotion.fast,
            left: x - _handle / 2,
            top: (KSize.touchMin - _handle) / 2,
            child: Container(
              key: const Key('length-handle'),
              width: _handle,
              height: _handle,
              decoration: BoxDecoration(
                color: k.primary,
                shape: BoxShape.circle,
                border: Border.all(color: k.sheet, width: 3),
              ),
            ),
          ),
        ],
      ),
    );

    final labels = Row(
      children: [
        for (var i = 0; i < stops; i++)
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                _short(kLengthStops[i]),
                style: KharisText.meta.copyWith(
                  color: i == index ? k.text : k.muted,
                  fontWeight: i == index ? FontWeight.w700 : null,
                ),
              ),
            ),
          ),
      ],
    );

    return Semantics(
      slider: true,
      label: 'How long have you got?',
      value: _spoken(kLengthStops[index]),
      increasedValue: index < stops - 1
          ? _spoken(kLengthStops[index + 1])
          : null,
      decreasedValue: index > 0 ? _spoken(kLengthStops[index - 1]) : null,
      onIncrease: index < stops - 1 ? () => go(index + 1) : null,
      onDecrease: index > 0 ? () => go(index - 1) : null,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'How many minutes have you got?',
            style: KharisText.meta.copyWith(color: k.muted),
          ),
          const SizedBox(height: KSpace.md),
          LayoutBuilder(
            builder: (context, constraints) {
              final column = constraints.maxWidth / stops;
              void at(Offset p) => go((p.dx / column).floor());
              return GestureDetector(
                key: const Key('length-line'),
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => at(d.localPosition),
                onHorizontalDragStart: (d) => at(d.localPosition),
                onHorizontalDragUpdate: (d) => at(d.localPosition),
                child: Column(
                  children: [bars, line(column * (index + 0.5)), labels],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
