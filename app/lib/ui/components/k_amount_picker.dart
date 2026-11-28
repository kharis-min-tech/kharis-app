import 'package:flutter/material.dart';

import '../../theme/kharis_theme.dart';
import 'k_icon.dart';
import 'k_layout.dart';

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
/// buttons, a caption under it, and a row of quick amounts. Selected quick
/// amount: inverse fill, so the state never rests on colour alone.
///
/// Every amount is in pence (an int, so no rounding errors): 150 is £1.50.
/// Tapping the figure calls [onEdit], for typing an amount the buttons do
/// not reach.
class KAmountPicker extends StatelessWidget {
  const KAmountPicker({
    super.key,
    required this.amount,
    required this.caption,
    required this.quickAmounts,
    required this.onChanged,
    this.onEdit,
    this.step = 500,
    this.min = 100,
    this.max = 10000000,
  });

  /// In pence.
  final int amount;

  /// Under the figure, e.g. "Tithe · one-off gift".
  final String caption;
  /// In pence.
  final List<int> quickAmounts;
  final ValueChanged<int> onChanged;
  final VoidCallback? onEdit;

  /// What − and + change the amount by, in pence.
  final int step;
  final int min;
  final int max;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final figure = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Shrinks rather than wraps: £10,000 at large text stays one line.
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            kMoney(amount),
            key: const Key('amount-figure'),
            maxLines: 1,
            style: KharisText.display.copyWith(color: k.text),
          ),
        ),
        const SizedBox(height: KSpace.xs),
        Text(
          caption,
          textAlign: TextAlign.center,
          style: KharisText.caption.copyWith(color: k.muted),
        ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            _StepButton(
              key: const Key('amount-less'),
              icon: KIcons.minus,
              label: '${kMoney(step)} less',
              onPressed: amount - step >= min
                  ? () => onChanged(amount - step)
                  : null,
            ),
            const SizedBox(width: KSpace.xl),
            Expanded(
              child: Semantics(
                button: onEdit != null,
                label: '${kMoney(amount)}, $caption',
                hint: onEdit == null ? null : 'Type an amount',
                onTap: onEdit,
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onEdit,
                  child: figure,
                ),
              ),
            ),
            const SizedBox(width: KSpace.xl),
            _StepButton(
              key: const Key('amount-more'),
              icon: KIcons.plus,
              label: '${kMoney(step)} more',
              onPressed: amount + step <= max
                  ? () => onChanged(amount + step)
                  : null,
            ),
          ],
        ),
        const SizedBox(height: KSpace.xxl),
        Row(
          children: [
            for (final (i, value) in quickAmounts.indexed) ...[
              if (i > 0) const SizedBox(width: KSpace.md),
              Expanded(
                child: _QuickAmount(
                  key: Key('amount-$value'),
                  amount: value,
                  selected: value == amount,
                  onTap: () => onChanged(value),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// A 48 round button with a line border: − or + by one step.
class _StepButton extends StatelessWidget {
  const _StepButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final String icon;
  final String label;
  final VoidCallback? onPressed;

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
            child: SizedBox.square(
              dimension: KSize.button,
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

/// One quick amount. Selected: inverse fill; otherwise a line border.
class _QuickAmount extends StatelessWidget {
  const _QuickAmount({
    super.key,
    required this.amount,
    required this.selected,
    required this.onTap,
  });

  final int amount;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final label = kMoney(amount);
    return Semantics(
      button: true,
      inMutuallyExclusiveGroup: true,
      selected: selected,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: selected ? k.inverse : kClear(k.inverse),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(KRadius.chip)),
          side: BorderSide(
            color: selected ? kClear(k.line) : k.line,
            width: KSize.outline,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: KSize.touchMin + 2),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: KSpace.xs),
                  child: Text(
                    label,
                    maxLines: 1,
                    style: KharisText.title.copyWith(
                      color: selected ? k.onInverse : k.text,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
