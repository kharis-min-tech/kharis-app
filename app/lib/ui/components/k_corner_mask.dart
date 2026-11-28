import 'package:flutter/widgets.dart';

/// Paints the four corners outside a rounded rectangle in [color].
///
/// A native view (a WebView playing video) is composited outside the Flutter
/// layer on Android, so ClipRRect does not round it. Painting the corners
/// in the colour behind it, on top of it, rounds it everywhere.
class KCornerMask extends CustomPainter {
  const KCornerMask({required this.radius, required this.color});

  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rounded = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    final corners = Path.combine(
      PathOperation.difference,
      Path()..addRect(rect),
      Path()..addRRect(rounded),
    );
    canvas.drawPath(
      corners,
      Paint()
        ..color = color
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(KCornerMask old) =>
      old.radius != radius || old.color != color;
}
