import 'package:flutter/material.dart';

import '../../theme/kharis_theme.dart';
import 'k_icon.dart';
import 'k_thumbnail.dart';

/// One tab of [KMethodTabs].
@immutable
class KMethodTab {
  const KMethodTab({required this.label, required this.icon, this.key});

  final String label;

  /// One of the [KIcons] paths.
  final String icon;

  /// Put on the tab, so tests and journeys can find it.
  final Key? key;
}

/// Folder tabs: equal tiles above one outlined panel. The selected tile is
/// open at the bottom and joins the panel, like a tab on a folder, so it
/// labels the panel and the panel needs no heading of its own. The others
/// are recessed (surface2) and stand clear of the panel.
///
/// Selected: the page colour, a 1px line outline joined to the panel's,
/// the emphasised icon tile and text-colour label. Others: surface2, muted
/// icon and label. Selection is also announced, so it never rests on colour.
class KMethodTabs extends StatelessWidget {
  const KMethodTabs({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onChanged,
    required this.child,
  });

  final List<KMethodTab> tabs;
  final int selected;
  final ValueChanged<int> onChanged;

  /// The selected tab's content, inside the panel.
  final Widget child;

  static const double _gap = KSpace.md;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final last = tabs.length - 1;
    const r = Radius.circular(KRadius.card);

    return LayoutBuilder(
      builder: (context, constraints) {
        final tileWidth = (constraints.maxWidth - _gap * last) / tabs.length;
        final left = selected * (tileWidth + _gap);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, tab) in tabs.indexed) ...[
                    if (i > 0) const SizedBox(width: _gap),
                    Expanded(
                      child: _Tile(
                        key: tab.key,
                        tab: tab,
                        selected: i == selected,
                        count: tabs.length,
                        index: i,
                        onTap: () => onChanged(i),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            CustomPaint(
              // Over the panel's fill, so the fill does not hide the line.
              foregroundPainter: _PanelOutline(
                line: k.line,
                gapStart: left,
                gapEnd: left + tileWidth,
                squareTopLeft: selected == 0,
                squareTopRight: selected == last,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: k.bg,
                  borderRadius: BorderRadius.only(
                    topLeft: selected == 0 ? Radius.zero : r,
                    topRight: selected == last ? Radius.zero : r,
                    bottomLeft: r,
                    bottomRight: r,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    KSpace.xl,
                    KSpace.xl,
                    KSpace.xl,
                    KSpace.x3,
                  ),
                  child: child,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.tab,
    required this.selected,
    required this.count,
    required this.index,
    required this.onTap,
  });

  final KMethodTab tab;
  final bool selected;
  final int count;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    const r = Radius.circular(KRadius.card);
    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: KSpace.sm,
        vertical: KSpace.xl,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (selected)
            KIconTile(tab.icon, emphasized: true)
          else
            SizedBox.square(
              dimension: KSize.thumb,
              child: Center(child: KIcon(tab.icon, color: k.muted)),
            ),
          const SizedBox(height: KSpace.md),
          Text(
            tab.label,
            textAlign: TextAlign.center,
            style: KharisText.itemTitle.copyWith(
              color: selected ? k.text : k.muted,
            ),
          ),
        ],
      ),
    );

    final tile = selected
        ? CustomPaint(
            foregroundPainter: _TileOutline(line: k.line),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: k.bg,
                borderRadius: const BorderRadius.vertical(top: r),
              ),
              child: content,
            ),
          )
        : Padding(
            // Others stand clear of the panel; the selected tile reaches it.
            padding: const EdgeInsets.only(bottom: KSpace.md),
            child: Material(
              color: k.surface2,
              borderRadius: const BorderRadius.all(r),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                overlayColor: WidgetStatePropertyAll(k.pressedOverlay),
                focusColor: k.focus.withValues(alpha: 0.24),
                child: content,
              ),
            ),
          );

    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: '${tab.label}, tab ${index + 1} of $count',
      onTap: selected ? null : onTap,
      excludeSemantics: true,
      child: tile,
    );
  }
}

/// The selected tile's outline: up the left side, over the rounded top and
/// down the right side, open at the bottom where it meets the panel.
class _TileOutline extends CustomPainter {
  const _TileOutline({required this.line});

  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    const r = KRadius.card;
    const h = 0.5; // Half the 1px stroke, so the line sits inside the box.
    final path = Path()
      ..moveTo(h, size.height)
      ..lineTo(h, r)
      ..arcToPoint(const Offset(r, h), radius: const Radius.circular(r - h))
      ..lineTo(size.width - r, h)
      ..arcToPoint(
        Offset(size.width - h, r),
        radius: const Radius.circular(r - h),
      )
      ..lineTo(size.width - h, size.height);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = line,
    );
  }

  @override
  bool shouldRepaint(_TileOutline old) => old.line != line;
}

/// The panel's outline, with a gap along the top where the selected tile
/// joins it. Under the first or last tile that top corner is square, so the
/// tile's side runs straight down into the panel's.
class _PanelOutline extends CustomPainter {
  const _PanelOutline({
    required this.line,
    required this.gapStart,
    required this.gapEnd,
    required this.squareTopLeft,
    required this.squareTopRight,
  });

  final Color line;
  final double gapStart;
  final double gapEnd;
  final bool squareTopLeft;
  final bool squareTopRight;

  @override
  void paint(Canvas canvas, Size size) {
    const r = KRadius.card;
    const h = 0.5;
    final w = size.width;
    final b = size.height;
    const radius = Radius.circular(r - h);
    final path = Path()..moveTo(gapEnd - h, h);
    if (squareTopRight) {
      path.moveTo(w - h, h);
    } else {
      path
        ..lineTo(w - r, h)
        ..arcToPoint(Offset(w - h, r), radius: radius);
    }
    path
      ..lineTo(w - h, b - r)
      ..arcToPoint(Offset(w - r, b - h), radius: radius)
      ..lineTo(r, b - h)
      ..arcToPoint(Offset(h, b - r), radius: radius);
    if (squareTopLeft) {
      path.lineTo(h, h);
    } else {
      path
        ..lineTo(h, r)
        ..arcToPoint(const Offset(r, h), radius: radius)
        ..lineTo(gapStart + h, h);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = line,
    );
  }

  @override
  bool shouldRepaint(_PanelOutline old) =>
      old.line != line ||
      old.gapStart != gapStart ||
      old.gapEnd != gapEnd ||
      old.squareTopLeft != squareTopLeft ||
      old.squareTopRight != squareTopRight;
}
