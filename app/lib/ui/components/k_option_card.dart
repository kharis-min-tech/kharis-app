import 'package:flutter/material.dart';

import '../../theme/kharis_theme.dart';
import 'k_icon.dart';
import 'k_thumbnail.dart';

/// The radio at the end of an option card or sort row. Selected: primary
/// fill with a check, so the state does not rest on colour alone.
class KRadioMark extends StatelessWidget {
  const KRadioMark({
    super.key,
    required this.selected,
    this.check = KIcons.check,
  });

  final bool selected;

  /// The tick drawn while selected.
  final String check;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? k.primary : null,
        border: selected
            ? null
            : Border.all(color: k.muted, width: KSize.outline),
      ),
      child: SizedBox.square(
        dimension: KSize.radio,
        child: selected
            ? Center(
                child: KIcon(check, size: KSize.radioMark, color: k.onPrimary),
              )
            : null,
      ),
    );
  }
}

/// One choice in a single-select group (a giving fund, a Bible version).
/// Selected: primaryTint fill, a 1.5px primaryText outline and a checked
/// radio (the handoff spec).
///
/// [expanded] is shown inside the same card, under the row, while the card
/// is selected: the option opens into its own content (Give's Building
/// fund opens into the project). The card is then one object, so nothing
/// it holds needs repeating.
class KOptionCard extends StatelessWidget {
  const KOptionCard({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.meta,
    this.icon,
    this.expanded,
  });

  final String title;
  final String? meta;
  final bool selected;
  final VoidCallback? onTap;

  /// One of the [KIcons] paths, shown in a leading tile.
  final String? icon;

  /// Shown under the row while [selected].
  final Widget? expanded;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    const radius = BorderRadius.all(Radius.circular(KRadius.card));
    final open = selected && expanded != null;

    final row = Semantics(
      container: true,
      button: true,
      inMutuallyExclusiveGroup: true,
      checked: selected,
      enabled: onTap != null,
      label: meta == null ? title : '$title, $meta',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: open ? null : radius,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: KSize.listRow),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: KSpace.xxl,
                vertical: KSpace.xl,
              ),
              child: Row(
                children: [
                  if (icon != null) ...[
                    KIconTile(icon!, emphasized: selected),
                    const SizedBox(width: KSpace.xl),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: KharisText.title.copyWith(color: k.text),
                        ),
                        if (meta != null)
                          Text(
                            meta!,
                            style: KharisText.meta.copyWith(color: k.muted),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: KSpace.xl),
                  KRadioMark(selected: selected, check: KLucide.check),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        // The tint is translucent, so lay it over the card surface.
        color: selected
            ? Color.alphaBlend(k.primaryTint, k.surface)
            : k.surface,
        borderRadius: radius,
        border: selected
            ? Border.all(color: k.primaryText, width: KSize.outline)
            : Border.all(color: k.border),
        boxShadow: context.isDarkTheme ? KShadow.cardDark : KShadow.cardLight,
      ),
      child: open
          ? ClipRRect(
              // Inside the 1.5px outline, so the content meets it cleanly.
              borderRadius: const BorderRadius.all(
                Radius.circular(KRadius.card - KSize.outline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [row, expanded!],
              ),
            )
          : row,
    );
  }
}
