import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/kharis_theme.dart';
import 'k_chip.dart';
import 'k_icon.dart';

/// An amount of money in pence, as people read it: "£1,250" for 125000,
/// "£1.50" for 150. Pence show only when there are some.
String kMoney(int pence) {
  final sign = pence < 0 ? '-' : '';
  final abs = pence.abs();
  final pounds = (abs ~/ 100).toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  final rest = abs % 100;
  return rest == 0
      ? '$sign£$pounds'
      : '$sign£$pounds.${rest.toString().padLeft(2, '0')}';
}

/// The amount of a gift: the figure in display type between outlined − and +
/// buttons, an optional caption under it, and a row of quick amounts
/// ([KAmountChips]).
///
/// Every amount is in pence (an int, so no rounding errors): 150 is £1.50.
/// With [onEdit], a pencil beside the figure shows it can be typed, and
/// tapping either calls [onEdit] for an amount the buttons do not reach.
/// Nothing shrinks to fit: when the figure is too wide for the row (a big
/// amount, or large text), it sits above the − and + instead.
class KAmountPicker extends StatelessWidget {
  const KAmountPicker({
    super.key,
    required this.amount,
    required this.quickAmounts,
    required this.onChanged,
    this.onEdit,
    this.caption,
    this.semanticContext,
    this.step = 500,
    this.min = 100,
    this.max = 10000000,
  });

  /// In pence.
  final int amount;

  /// Under the figure. Leave null when the screen already shows what it
  /// would say.
  final String? caption;

  /// Read after the amount by screen readers, e.g. "Tithe, one-off gift",
  /// when there is no [caption] to read.
  final String? semanticContext;

  /// In pence.
  final List<int> quickAmounts;
  final ValueChanged<int> onChanged;
  final VoidCallback? onEdit;

  /// What − and + change the amount by, in pence.
  final int step;
  final int min;
  final int max;

  /// The − and + buttons and the gap between each and the figure (8, the
  /// spec's gap between touch targets, as the figure is tappable too).
  static const double _buttonsWidth = KSize.button * 2 + KSpace.md * 2;

  /// The pencil and the gap before it.
  static const double _pencilWidth = KSize.iconMd + KSpace.sm;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final figureStyle = KharisText.display.copyWith(color: k.text);
    final figure = Semantics(
      button: onEdit != null,
      label: [kMoney(amount), ?(caption ?? semanticContext)].join(', '),
      hint: onEdit == null ? null : 'Type an amount',
      onTap: onEdit,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onEdit,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // The same width as the pencil, so the figure itself is
                // centred.
                if (onEdit != null) const SizedBox(width: _pencilWidth),
                Flexible(
                  child: Text(
                    kMoney(amount),
                    key: const Key('amount-figure'),
                    textAlign: TextAlign.center,
                    style: figureStyle,
                  ),
                ),
                if (onEdit != null) ...[
                  const SizedBox(width: KSpace.sm),
                  KIcon(
                    KLucide.pencil,
                    key: const Key('amount-edit'),
                    size: KSize.iconMd,
                    color: k.muted,
                  ),
                ],
              ],
            ),
            if (caption case final caption?) ...[
              const SizedBox(height: KSpace.xs),
              Text(
                KharisText.noOrphan(caption),
                textAlign: TextAlign.center,
                style: KharisText.caption.copyWith(color: k.muted),
              ),
            ],
          ],
        ),
      ),
    );
    final less = KStepButton(
      key: const Key('amount-less'),
      icon: KLucide.minus,
      label: '${kMoney(step)} less',
      onPressed: amount - step >= min ? () => onChanged(amount - step) : null,
    );
    final more = KStepButton(
      key: const Key('amount-more'),
      icon: KLucide.plus,
      label: '${kMoney(step)} more',
      onPressed: amount + step <= max ? () => onChanged(amount + step) : null,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            // Decided on the widest of the quick amounts and the current
            // one, not the current one alone, so the layout stays the same
            // as the amount changes: only a typed amount wider than every
            // chip can move the figure above the buttons.
            var widest = 0.0;
            for (final value in {amount, ...quickAmounts}) {
              final painter = TextPainter(
                text: TextSpan(text: kMoney(value), style: figureStyle),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
                maxLines: 1,
              )..layout();
              widest = math.max(widest, painter.width);
              painter.dispose();
            }
            final pencil = onEdit == null ? 0.0 : _pencilWidth * 2;
            final fits =
                widest + pencil <= constraints.maxWidth - _buttonsWidth;
            if (fits) {
              return Row(
                children: [
                  less,
                  const SizedBox(width: KSpace.md),
                  Expanded(child: figure),
                  const SizedBox(width: KSpace.md),
                  more,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                figure,
                const SizedBox(height: KSpace.xl),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    less,
                    const SizedBox(width: KSpace.x3),
                    more,
                  ],
                ),
              ],
            );
          },
        ),
        const SizedBox(height: KSpace.xxl),
        KAmountChips(
          labels: [for (final v in quickAmounts) kMoney(v)],
          keys: [for (final v in quickAmounts) Key('amount-$v')],
          selected: quickAmounts.indexOf(amount),
          onSelected: (i) => onChanged(quickAmounts[i]),
        ),
      ],
    );
  }
}

/// A 48 round button with a line border, for − and + by one step. [size]
/// may go down to 44 (the touch minimum) where space is tight.
class KStepButton extends StatelessWidget {
  const KStepButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.size = KSize.button,
  });

  /// One of the [KIcons] paths.
  final String icon;

  /// Announced by screen readers, e.g. "£5 more".
  final String label;

  /// Null disables the button (40% opacity).
  final VoidCallback? onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      onTap: onPressed,
      excludeSemantics: true,
      child: Opacity(
        opacity: onPressed == null ? KRatio.disabled : 1,
        child: Material(
          type: MaterialType.transparency,
          shape: CircleBorder(
            side: BorderSide(color: k.line, width: KSize.outline),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            overlayColor: WidgetStatePropertyAll(k.pressedOverlay),
            focusColor: k.focus.withValues(alpha: 0.24),
            child: SizedBox.square(
              dimension: math.max(size, KSize.touchMin),
              child: Center(
                child: KIcon(icon, size: KSize.iconMd, color: k.text),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Quick amounts as [KChip]s: one row of equal widths when they fit, else
/// as many equal columns as fit, so a label is never cut off at large text.
/// The selected chip has the inverse fill.
class KAmountChips extends StatelessWidget {
  const KAmountChips({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.keys,
  });

  final List<String> labels;

  /// Index into [labels]; -1 for none.
  final int selected;
  final ValueChanged<int> onSelected;

  /// One per label, for tests and journeys.
  final List<Key>? keys;

  /// The touch minimum, so every chip is at least 44 wide.
  static const double _minWidth = KSize.touchMin;
  static const double _gap = KSpace.md;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scaler = MediaQuery.textScalerOf(context);
        var widest = _minWidth;
        for (final label in labels) {
          final painter = TextPainter(
            text: TextSpan(
              text: label,
              style: KharisText.itemTitle.copyWith(fontWeight: FontWeight.w700),
            ),
            textDirection: Directionality.of(context),
            textScaler: scaler,
            maxLines: 1,
          )..layout();
          // KChip's own padding: 12 each side.
          widest = math.max(widest, painter.width + KSpace.xl * 2);
          painter.dispose();
        }
        var fit = labels.length;
        while (fit > 1 &&
            fit * widest + (fit - 1) * _gap > constraints.maxWidth) {
          fit--;
        }
        // Balanced rows: 3 + 3 rather than 5 + 1.
        final rowCount = (labels.length / fit).ceil();
        final columns = (labels.length / rowCount).ceil();
        final rows = <Widget>[];
        for (var start = 0; start < labels.length; start += columns) {
          final end = math.min(start + columns, labels.length);
          rows.add(
            Row(
              children: [
                for (var i = start; i < start + columns; i++) ...[
                  if (i > start) const SizedBox(width: _gap),
                  Expanded(
                    child: i < end
                        ? KChip(
                            key: keys?[i],
                            label: labels[i],
                            selected: i == selected,
                            onTap: () => onSelected(i),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, row) in rows.indexed) ...[
              if (i > 0) const SizedBox(height: _gap),
              row,
            ],
          ],
        );
      },
    );
  }
}
