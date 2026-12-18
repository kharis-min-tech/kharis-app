import 'package:flutter/widgets.dart';

/// Moves between the app's tabs along the nav: when [index] changes, the new
/// tab slides in a little from the side it lies on (from the right when it
/// sits right of the old one in the nav) as it fades in. Material's shared
/// axis, horizontal. Without it a tab change was a hard cut.
///
/// Nothing moves when reduce motion is on.
class KTabMotion extends StatefulWidget {
  const KTabMotion({super.key, required this.index, required this.child});

  /// The tab on screen, in nav order.
  final int index;
  final Widget child;

  /// How long the new tab takes to settle.
  static const Duration duration = Duration(milliseconds: 260);

  /// How far, in logical pixels, the new tab starts from its place.
  static const double travel = 32;

  @override
  State<KTabMotion> createState() => _KTabMotionState();
}

class _KTabMotionState extends State<KTabMotion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: KTabMotion.duration,
    value: 1,
  );
  late final Animation<double> _settle = CurvedAnimation(
    parent: _motion,
    curve: Curves.easeOutCubic,
  );

  /// 1 when the new tab lies right of the old one, -1 when left.
  double _side = 1;

  @override
  void didUpdateWidget(KTabMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index == oldWidget.index) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _motion.value = 1;
      return;
    }
    _side = widget.index > oldWidget.index ? 1 : -1;
    _motion.forward(from: 0);
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The same widgets at rest as in motion: changing the tree's shape would
    // rebuild the tabs' navigators and lose their pages.
    return FadeTransition(
      opacity: _settle,
      child: AnimatedBuilder(
        animation: _settle,
        child: widget.child,
        builder: (context, child) => Transform.translate(
          offset: Offset((1 - _settle.value) * KTabMotion.travel * _side, 0),
          child: child,
        ),
      ),
    );
  }
}
