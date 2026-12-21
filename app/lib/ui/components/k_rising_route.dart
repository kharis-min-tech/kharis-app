import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// A full-screen page that rises from the bottom and sits ON TOP of where the
/// member was: the message player, Moments, the notepad. Closing it slides it
/// back down. Drill-in pages (a series, History, a playlist) keep the
/// platform's sideways slide; this is only for overlays.
///
/// With [dismissible] the page follows a downward drag that starts at its top
/// (anywhere on a page that is not scrolled down), closes when let go past a
/// quarter of the way or flicked down, and settles back otherwise. Editors
/// pass false: a stray swipe must not throw away what was typed.
///
/// The page underneath stays still (a full-screen dialog to the navigator).
/// With reduce motion on, the page appears and disappears without sliding;
/// a drag still follows the finger, since that is direct manipulation.
class KRisingRoute<T> extends PageRoute<T> {
  KRisingRoute({required this.builder, this.dismissible = true, super.settings})
    : super(fullscreenDialog: true);

  final WidgetBuilder builder;

  /// Whether a downward drag closes the page.
  final bool dismissible;

  static const Duration _rise = Duration(milliseconds: 300);
  static const Duration _fall = Duration(milliseconds: 250);

  /// Let go this far down (as a fraction of the screen) and the page closes.
  static const double _closeAt = 0.25;

  /// A flick faster than this (logical pixels per second) decides on its
  /// own, as for Material's bottom sheet.
  static const double _flick = 700;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get opaque => true;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => _rise;

  @override
  Duration get reverseTransitionDuration => _fall;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final page = Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: builder(context),
    );
    return dismissible ? _DragToClose(route: this, child: page) : page;
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // A drag moves the page 1:1 with the finger, and its settle runs on the
    // same linear clock; only button and system-back closes are curved.
    final tracking = popGestureInProgress;
    if (!tracking && MediaQuery.disableAnimationsOf(context)) return child;
    final position = tracking
        ? animation
        : CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0, 1),
        end: Offset.zero,
      ).animate(position),
      child: child,
    );
  }

  // ── Drag to close ──────────────────────────────────────────────────────────
  // The same hand-off Flutter's iOS swipe-back uses: the navigator is told a
  // user gesture is running, the route's own controller follows the finger,
  // and on release the route either pops or animates back to fully open.

  bool get _canDrag =>
      isCurrent &&
      !isFirst &&
      !willHandlePopInternally &&
      popDisposition != RoutePopDisposition.doNotPop &&
      animation!.status == AnimationStatus.completed &&
      !navigator!.userGestureInProgress;

  void _dragStart() => navigator!.didStartUserGesture();

  bool get _fullyOpen => controller!.value >= 1;

  /// [fraction] of the screen moved down (negative: back up).
  void _dragUpdate(double fraction) => controller!.value -= fraction;

  /// [velocity] in logical pixels per second, positive downwards.
  void _dragEnd(double velocity) {
    final controller = this.controller!;
    final close = velocity.abs() >= _flick
        ? velocity > 0
        : controller.value < 1 - _closeAt;
    if (close) {
      navigator!.pop();
      // pop() reverses over the full fall time; finish from where the
      // finger left it instead.
      if (controller.isAnimating) {
        unawaited(
          controller.animateBack(
            0,
            duration: _fall * controller.value,
            curve: Curves.easeOut,
          ),
        );
      }
    } else {
      unawaited(
        controller.animateTo(
          1,
          duration: _rise * (1 - controller.value),
          curve: Curves.easeOut,
        ),
      );
    }
    if (!controller.isAnimating) {
      navigator?.didStopUserGesture();
      return;
    }
    late final AnimationStatusListener done;
    done = (status) {
      if (status.isAnimating) return;
      navigator?.didStopUserGesture();
      controller.removeStatusListener(done);
    };
    controller.addStatusListener(done);
  }
}

/// [KRisingRoute] for go_router: `pageBuilder: (_, state) =>
/// KRisingPage(key: state.pageKey, child: ...)`.
class KRisingPage<T> extends Page<T> {
  const KRisingPage({
    required this.child,
    this.dismissible = true,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
  });

  final Widget child;
  final bool dismissible;

  @override
  Route<T> createRoute(BuildContext context) {
    // Reads the route's current page, so a rebuilt page's child shows.
    late final KRisingRoute<T> route;
    route = KRisingRoute<T>(
      settings: this,
      dismissible: dismissible,
      builder: (_) => (route.settings as KRisingPage<T>).child,
    );
    return route;
  }
}

/// Watches the pointer for a downward drag that starts at the page's top and
/// hands it to the route. Listens to raw pointer events, so it never competes
/// with the page's own gestures, and holds the page's scrolling still while
/// it drags (otherwise dragging back up would scroll the content too).
class _DragToClose extends StatefulWidget {
  const _DragToClose({required this.route, required this.child});

  final KRisingRoute<dynamic> route;
  final Widget child;

  @override
  State<_DragToClose> createState() => _DragToCloseState();
}

class _DragToCloseState extends State<_DragToClose> {
  /// Whether the page's main vertical scroll is at its top. A page with no
  /// scrolling is always at its top.
  bool _atTop = true;

  int? _pointer;
  Offset _start = Offset.zero;
  bool _fromTop = false;
  VelocityTracker? _velocity;

  /// True while this drag owns the page: its scrolling is held still.
  final ValueNotifier<bool> _dragging = ValueNotifier(false);

  ScrollBehavior? _behavior;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final inherited = ScrollConfiguration.of(context);
    _behavior = inherited.copyWith(
      physics: _HoldWhileDragging(
        _dragging,
        parent: inherited.getScrollPhysics(context),
      ),
    );
  }

  @override
  void dispose() {
    _dragging.dispose();
    super.dispose();
  }

  double get _height => MediaQuery.sizeOf(context).height;

  /// Scrolling reports [ScrollNotification]s; a scrollable's first layout
  /// (a list restored down the page, Moments opened on its third short)
  /// only a [ScrollMetricsNotification].
  bool _onScroll(Notification notification) {
    final (depth, metrics) = switch (notification) {
      ScrollNotification(:final depth, :final metrics) => (depth, metrics),
      ScrollMetricsNotification(:final depth, :final metrics) => (
        depth,
        metrics,
      ),
      _ => (-1, null),
    };
    if (depth == 0 &&
        metrics != null &&
        axisDirectionToAxis(metrics.axisDirection) == Axis.vertical) {
      _atTop = metrics.extentBefore <= 0;
    }
    return false;
  }

  void _down(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _start = event.position;
    _fromTop = _atTop && widget.route._canDrag;
    _velocity = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.position);
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    _velocity?.addPosition(event.timeStamp, event.position);
    if (!_dragging.value) {
      if (!_fromTop) return;
      final moved = event.position - _start;
      final slop = computeHitSlop(
        event.kind,
        MediaQuery.gestureSettingsOf(context),
      );
      if (moved.dy.abs() <= slop && moved.dx.abs() <= slop) return;
      // Only a drag that sets off downwards, more down than across, closes:
      // a sideways swipe belongs to a rail or the seek bar.
      if (moved.dy <= 0 || moved.dy.abs() <= moved.dx.abs()) {
        _fromTop = false;
        return;
      }
      _dragging.value = true;
      widget.route._dragStart();
      widget.route._dragUpdate((moved.dy - slop) / _height);
      return;
    }
    widget.route._dragUpdate(event.delta.dy / _height);
    // Dragged all the way back up: the page is fully open again and the
    // rest of this gesture scrolls it as usual.
    if (widget.route._fullyOpen && event.delta.dy < 0) {
      _finish(0);
      _fromTop = false;
    }
  }

  void _up(PointerEvent event) {
    if (event.pointer != _pointer) return;
    final velocity = _velocity?.getVelocity().pixelsPerSecond.dy ?? 0;
    if (_dragging.value) {
      _finish(event is PointerUpEvent ? velocity : 0);
    }
    _pointer = null;
    _velocity = null;
  }

  void _finish(double velocity) {
    widget.route._dragEnd(velocity);
    // Release the scroll hold once this pointer event has reached the page's
    // own scroll gesture, so it does not fling off the release.
    scheduleMicrotask(() => _dragging.value = false);
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<Notification>(
      onNotification: _onScroll,
      child: Listener(
        onPointerDown: _down,
        onPointerMove: _move,
        onPointerUp: _up,
        onPointerCancel: _up,
        child: ScrollConfiguration(behavior: _behavior!, child: widget.child),
      ),
    );
  }
}

/// Holds every scrollable on the page still while [dragging] is set.
class _HoldWhileDragging extends ScrollPhysics {
  const _HoldWhileDragging(this.dragging, {super.parent});

  final ValueListenable<bool> dragging;

  @override
  _HoldWhileDragging applyTo(ScrollPhysics? ancestor) =>
      _HoldWhileDragging(dragging, parent: buildParent(ancestor));

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) =>
      dragging.value ? 0 : super.applyPhysicsToUserOffset(position, offset);

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) => dragging.value
      ? super.createBallisticSimulation(position, 0)
      : super.createBallisticSimulation(position, velocity);
}
