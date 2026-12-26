import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';

import '../../theme/kharis_theme.dart';

/// A hand-drawn line from [from] to [to]: a gentle curve traced twice with
/// a little wobble, like a pencil going over it, ending in a small open
/// arrowhead at [to]. [progress] (0 to 1) draws it from [from], so it can be
/// animated in. [seed] keeps the wobble the same between frames.
class KSketchLinePainter extends CustomPainter {
  const KSketchLinePainter({
    required this.from,
    required this.to,
    required this.color,
    this.progress = 1,
    this.seed = 0,
    this.strokeWidth = 1.6,
  });

  final Offset from;
  final Offset to;
  final Color color;
  final double progress;
  final int seed;
  final double strokeWidth;

  Path _stroke(double jitter, int pass) {
    final random = math.Random(seed * 31 + pass);
    double wobble() => (random.nextDouble() - 0.5) * jitter;
    final dx = to.dx - from.dx;
    final dy = to.dy - from.dy;
    // Bow the curve sideways, the way a hand swings a line.
    final c1 = Offset(from.dx + dx * 0.1 + wobble() + 18, from.dy + dy * 0.45);
    final c2 = Offset(to.dx - dx * 0.35 + wobble() - 10, to.dy - dy * 0.4);
    return Path()
      ..moveTo(from.dx + wobble(), from.dy + wobble())
      ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, to.dx, to.dy);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = strokeWidth;
    final faint = Paint()
      ..color = color.withValues(alpha: color.a * 0.45)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth * 0.8;

    for (final (pass, pen) in [(0, paint), (1, faint)]) {
      final path = _stroke(pass == 0 ? 3 : 6, pass);
      for (final PathMetric metric in path.computeMetrics()) {
        canvas.drawPath(
          metric.extractPath(0, metric.length * progress.clamp(0, 1)),
          pen,
        );
        if (pass == 0 && progress >= 1) {
          final tangent = metric.getTangentForOffset(metric.length);
          if (tangent != null) {
            _arrow(canvas, tangent.position, tangent.angle, paint);
          }
        }
      }
    }
  }

  void _arrow(Canvas canvas, Offset tip, double angle, Paint paint) {
    const length = 7.0;
    const spread = 0.5;
    final back = angle + math.pi;
    canvas.drawPath(
      Path()
        ..moveTo(
          tip.dx + length * math.cos(back - spread),
          tip.dy - length * math.sin(back - spread),
        )
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(
          tip.dx + length * math.cos(back + spread),
          tip.dy - length * math.sin(back + spread),
        ),
      paint,
    );
  }

  @override
  bool shouldRepaint(KSketchLinePainter old) =>
      old.from != from ||
      old.to != to ||
      old.color != color ||
      old.progress != progress ||
      old.seed != seed ||
      old.strokeWidth != strokeWidth;
}

/// A post-it: a square of soft colour, tilted by [angle] (radians), with a
/// strip of tape across the top, a shadow, the [text] and an optional
/// [label] such as "12:34" or "Ade · 3:10" above it.
class KPostItNote extends StatefulWidget {
  const KPostItNote({
    super.key,
    required this.text,
    this.label,
    this.angle = -0.035,
    this.width = 200,
    this.maxLines = 4,
    this.alt = false,
    this.onTap,
    this.onScroll,
  });

  final String text;
  final String? label;
  final double angle;
  final double width;

  /// How many lines show at once; longer text scrolls inside the note.
  final int maxLines;

  /// The second colour, so a friend's note reads apart from the member's.
  final bool alt;
  final VoidCallback? onTap;

  /// Told each time the member starts scrolling the text.
  final VoidCallback? onScroll;

  @override
  State<KPostItNote> createState() => _KPostItNoteState();
}

class _KPostItNoteState extends State<KPostItNote> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final paper = widget.alt ? k.highlightTint : k.primaryTint;
    final ink = widget.alt ? k.highlightText : k.primaryText;
    final style = KharisText.link.copyWith(color: k.text, height: 1.35);
    const hPad = KSpace.xl;
    final lineHeight = MediaQuery.textScalerOf(
      context,
    ).scale(style.fontSize! * style.height!);

    // The text keeps to [maxLines] of height and scrolls inside the note
    // past that; the scrollbar shows only when there is more to read.
    final body = ConstrainedBox(
      constraints: BoxConstraints(maxHeight: lineHeight * widget.maxLines),
      child: NotificationListener<ScrollStartNotification>(
        onNotification: (_) {
          widget.onScroll?.call();
          return false;
        },
        child: RawScrollbar(
          controller: _scroll,
          // Always shown when the text scrolls, so it is clear there is
          // more: a solid thumb on a faint track.
          thumbVisibility: true,
          trackVisibility: true,
          thickness: 4,
          radius: const Radius.circular(2),
          thumbColor: k.highlightLight,
          trackColor: k.highlightLight.withValues(alpha: 0.18),
          trackRadius: const Radius.circular(2),
          trackBorderColor: const Color(0x00000000),
          // The scrollbar insets itself by the screen's safe areas by
          // default, which leaves a box this small no room to draw in.
          padding: EdgeInsets.zero,
          child: SingleChildScrollView(
            key: const Key('postit-scroll'),
            controller: _scroll,
            // Room so the text never runs under the scrollbar.
            padding: const EdgeInsets.only(right: KSpace.md),
            child: Text(widget.text, style: style),
          ),
        ),
      ),
    );

    final note = Container(
      width: widget.width,
      padding: const EdgeInsets.fromLTRB(hPad, KSpace.x3, hPad, KSpace.xl),
      decoration: BoxDecoration(
        color: paper,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(2),
          topRight: Radius.circular(2),
          bottomLeft: Radius.circular(2),
          // A curled corner.
          bottomRight: Radius.circular(14),
        ),
        boxShadow: context.isDarkTheme
            ? KShadow.floatingDark
            : KShadow.floatingLight,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.label != null) ...[
            Text(
              widget.label!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: KharisText.small.copyWith(color: ink),
            ),
            const SizedBox(height: KSpace.xs),
          ],
          body,
        ],
      ),
    );

    final taped = Stack(
      clipBehavior: Clip.none,
      children: [
        note,
        // The tape: a faint strip in the note's own colour, barely over
        // the top edge.
        Positioned(
          top: -3,
          left: widget.width / 2 - 18,
          child: Transform.rotate(
            angle: 0.05,
            child: Container(
              width: 36,
              height: 8,
              decoration: BoxDecoration(
                color: ink.withValues(alpha: 0.14),
                borderRadius: const BorderRadius.all(Radius.circular(1)),
              ),
            ),
          ),
        ),
      ],
    );

    final tilted = Transform.rotate(angle: widget.angle, child: taped);
    if (widget.onTap == null) return tilted;
    return Semantics(
      button: true,
      child: GestureDetector(onTap: widget.onTap, child: tilted),
    );
  }
}

/// A page torn from a spiral notepad: ruled lines, a margin rule and
/// binding holes along the top, tilted by [angle], with [text] written on
/// it and an optional [label] such as "12:34" above.
class KNotepadPaper extends StatelessWidget {
  const KNotepadPaper({
    super.key,
    required this.text,
    this.label,
    this.angle = 0.025,
    this.width = 210,
    this.maxLines = 4,
    this.onTap,
  });

  final String text;
  final String? label;
  final double angle;
  final double width;
  final int maxLines;
  final VoidCallback? onTap;

  /// Distance between ruled lines, matched to the text's line height.
  static const double _rule = 19;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final style = KharisText.meta.copyWith(
      color: k.text,
      height: _rule / KharisText.meta.fontSize!,
    );

    final page = Container(
      width: width,
      decoration: BoxDecoration(
        color: k.surface,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(3),
          topRight: Radius.circular(3),
          bottomLeft: Radius.circular(3),
          bottomRight: Radius.circular(12),
        ),
        border: Border.all(color: k.border),
        boxShadow: context.isDarkTheme
            ? KShadow.floatingDark
            : KShadow.floatingLight,
      ),
      child: CustomPaint(
        painter: _RuledPaper(
          rule: _rule,
          top: 30 + (label == null ? 0 : 16),
          line: k.line,
          margin: k.highlight.withValues(alpha: 0.55),
          hole: k.bg,
          holeEdge: k.line,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 22, KSpace.xl, KSpace.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (label != null)
                Text(
                  label!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KharisText.small.copyWith(color: k.primaryText),
                ),
              Text(
                text,
                maxLines: maxLines,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ],
          ),
        ),
      ),
    );

    final tilted = Transform.rotate(angle: angle, child: page);
    if (onTap == null) return tilted;
    return Semantics(
      button: true,
      child: GestureDetector(onTap: onTap, child: tilted),
    );
  }
}

class _RuledPaper extends CustomPainter {
  const _RuledPaper({
    required this.rule,
    required this.top,
    required this.line,
    required this.margin,
    required this.hole,
    required this.holeEdge,
  });

  final double rule;
  final double top;
  final Color line;
  final Color margin;
  final Color hole;
  final Color holeEdge;

  @override
  void paint(Canvas canvas, Size size) {
    final rulePaint = Paint()
      ..color = line
      ..strokeWidth = 1;
    for (var y = top; y < size.height - 6; y += rule) {
      canvas.drawLine(Offset(8, y), Offset(size.width - 8, y), rulePaint);
    }
    canvas.drawLine(
      const Offset(20, 14),
      Offset(20, size.height - 6),
      Paint()
        ..color = margin
        ..strokeWidth = 1.2,
    );
    final holes = ((size.width - 24) / 18).floor();
    for (var i = 0; i < holes; i++) {
      final c = Offset(18 + i * 18.0, 8);
      canvas
        ..drawCircle(c, 3, Paint()..color = hole)
        ..drawCircle(
          c,
          3,
          Paint()
            ..color = holeEdge
            ..style = PaintingStyle.stroke,
        );
    }
  }

  @override
  bool shouldRepaint(_RuledPaper old) =>
      old.rule != rule ||
      old.top != top ||
      old.line != line ||
      old.margin != margin ||
      old.hole != hole ||
      old.holeEdge != holeEdge;
}
