import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/kharis_theme.dart';

/// A hero card on ink, for the top of a page: soft rings in the highlight
/// colour drift off its top-right corner and a faint soundwave runs along
/// its foot. The whole card opens [onTap] when set.
class KInkPanel extends StatelessWidget {
  const KInkPanel({
    super.key,
    required this.child,
    this.onTap,
    this.semanticLabel,
    this.padding = const EdgeInsets.all(KSpace.x3),
  });

  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    const radius = BorderRadius.all(Radius.circular(KRadius.card));
    final body = Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _InkDecor(ring: k.highlight, wave: k.onInk),
            ),
          ),
        ),
        Padding(padding: padding, child: child),
      ],
    );

    return Semantics(
      container: true,
      button: onTap != null,
      label: semanticLabel,
      child: Material(
        color: k.ink,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: onTap == null ? body : InkWell(onTap: onTap, child: body),
      ),
    );
  }
}

class _InkDecor extends CustomPainter {
  const _InkDecor({required this.ring, required this.wave});

  final Color ring;
  final Color wave;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width + 10, -10);
    for (var i = 0; i < 4; i++) {
      canvas.drawCircle(
        centre,
        48.0 + i * 30,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = ring.withValues(alpha: 0.22 - i * 0.045),
      );
    }
    final path = Path()..moveTo(0, size.height - 14);
    for (double x = 0; x <= size.width; x += 4) {
      path.lineTo(
        x,
        size.height -
            14 +
            math.sin(x / 18) * 4 * math.cos(x / 61) +
            math.sin(x / 7) * 1.2,
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = wave.withValues(alpha: 0.12),
    );
  }

  @override
  bool shouldRepaint(_InkDecor old) => old.ring != ring || old.wave != wave;
}

/// A ring that fills clockwise from the top to [value] (0 to 1), with
/// [child] in the middle. Fills in with a short sweep when it first shows.
class KProgressRing extends StatelessWidget {
  const KProgressRing({
    super.key,
    required this.value,
    required this.color,
    required this.track,
    this.size = 84,
    this.stroke = 8,
    this.child,
  });

  final double value;
  final Color color;
  final Color track;
  final double size;
  final double stroke;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final target = value.clamp(0.0, 1.0);
    final still = MediaQuery.disableAnimationsOf(context);
    return SizedBox.square(
      dimension: size,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: still ? target : 0, end: target),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (context, v, child) => CustomPaint(
          painter: _RingPainter(v, color, track, stroke),
          child: child,
        ),
        child: Center(child: child),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.value, this.color, this.track, this.stroke);

  final double value;
  final Color color;
  final Color track;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    canvas.drawArc(
      rect,
      0,
      2 * math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = track,
    );
    if (value <= 0) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * value,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value ||
      old.color != color ||
      old.track != track ||
      old.stroke != stroke;
}
