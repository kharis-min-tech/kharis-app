import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/features/giving/data/giving_pages.dart';
import 'package:kharis_app/shared/providers/campus_config_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

/// What a gift on Home's Give card goes to.
const List<String> kGiveFunds = ['Tithe', 'Offering', 'Projects'];

/// The amounts Home's Give card offers; the last lets the member choose.
const List<String> kGiveAmounts = ['£10', '£25', '£50', 'Other'];

/// Home's way into giving: who the gift goes to, 2 Corinthians 9:7, a fund
/// and an amount to start from, and the Give button, which opens the Give
/// screen.
class HomeGiveCard extends ConsumerStatefulWidget {
  const HomeGiveCard({super.key});

  @override
  ConsumerState<HomeGiveCard> createState() => _HomeGiveCardState();
}

class _HomeGiveCardState extends ConsumerState<HomeGiveCard> {
  String _fund = 'Offering';
  String _amount = '£25';

  String get _buttonLabel =>
      _amount == 'Other' ? 'Choose an amount' : 'Give $_amount · $_fund';

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final branch = ref.watch(homeBranchProvider).valueOrNull;

    return KCard(
      key: const Key('home-give'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Give',
              style: KharisText.section.copyWith(color: k.text),
            ),
          ),
          if (branch != null) ...[
            const SizedBox(height: KSpace.xxs),
            Text(
              'To ${givingRecipient(name: branch)}',
              style: KharisText.meta.copyWith(color: k.muted),
            ),
          ],
          const SizedBox(height: KSpace.lg),
          Text.rich(
            TextSpan(
              style: KharisText.meta.copyWith(color: k.muted),
              children: [
                const TextSpan(text: '“God loveth a cheerful giver.” '),
                TextSpan(
                  text: '2 Corinthians 9:7',
                  style: KharisText.itemTitle.copyWith(color: k.highlightText),
                ),
              ],
            ),
          ),
          const SizedBox(height: KSpace.xxl),
          _FundPicker(
            selected: _fund,
            onSelected: (fund) => setState(() => _fund = fund),
          ),
          const SizedBox(height: KSpace.xxl),
          _AmountPicker(
            selected: _amount,
            onSelected: (amount) => setState(() => _amount = amount),
          ),
          const SizedBox(height: KSpace.xxl),
          KButton(
            key: const Key('home-give-button'),
            label: _buttonLabel,
            size: KButtonSize.cta,
            expand: true,
            // Give is a tab: go there rather than stack it over Home.
            onPressed: () => context.go('/give'),
          ),
          const SizedBox(height: KSpace.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              KIcon(KIcons.lock, size: KSize.iconXs, color: k.muted),
              const SizedBox(width: KSpace.sm),
              Flexible(
                child: Text(
                  'Secure. Gift Aid can add 25% if you pay UK tax.',
                  style: KharisText.caption.copyWith(color: k.muted),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Tithe, Offering or Projects, as one segmented control on surface2: the
/// chosen one raised on the sheet colour.
class _FundPicker extends StatelessWidget {
  const _FundPicker({required this.selected, required this.onSelected});

  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    const radius = BorderRadius.all(Radius.circular(KRadius.chip));

    return Semantics(
      label: 'Give to',
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(color: k.surface2, borderRadius: radius),
        child: Padding(
          padding: const EdgeInsets.all(KSpace.xs),
          child: Row(
            children: [
              for (final (i, fund) in kGiveFunds.indexed) ...[
                if (i > 0) const SizedBox(width: KSpace.xs),
                Expanded(
                  child: _Choice(
                    key: Key('home-give-fund-$fund'),
                    label: fund,
                    selected: fund == selected,
                    onTap: () => onSelected(fund),
                    height: KSize.chip,
                    background: fund == selected ? k.sheet : null,
                    foreground: fund == selected ? k.text : k.muted,
                    shadow: fund == selected && !context.isDarkTheme
                        ? KShadow.cardLight
                        : null,
                    style: KharisText.itemTitle,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// £10, £25, £50 or Other: the chosen one in inverse, the rest outlined.
class _AmountPicker extends StatelessWidget {
  const _AmountPicker({required this.selected, required this.onSelected});

  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final k = context.k;

    return Semantics(
      label: 'Amount',
      container: true,
      child: Row(
        children: [
          for (final (i, amount) in kGiveAmounts.indexed) ...[
            if (i > 0) const SizedBox(width: KSpace.md),
            Expanded(
              child: _Choice(
                key: Key('home-give-amount-$amount'),
                label: amount,
                selected: amount == selected,
                onTap: () => onSelected(amount),
                height: KSize.button,
                background: amount == selected ? k.inverse : null,
                foreground: amount == selected ? k.onInverse : k.text,
                border: amount == selected ? null : k.line,
                style: KharisText.title,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One choice in a picker: read as a selected (or not) button.
class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.height,
    required this.foreground,
    required this.style,
    this.background,
    this.border,
    this.shadow,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final double height;
  final Color foreground;
  final TextStyle style;
  final Color? background;
  final Color? border;
  final List<BoxShadow>? shadow;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(KRadius.chip));

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: AnimatedContainer(
        duration: KMotion.fast,
        height: height,
        decoration: BoxDecoration(
          color: background,
          borderRadius: radius,
          border: border == null
              ? null
              : Border.all(color: border!, width: KSize.outline),
          boxShadow: shadow,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.copyWith(color: foreground),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
