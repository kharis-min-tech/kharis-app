import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/kharis_theme.dart';
import 'k_icon.dart';

/// Small confirmations. The rule for all of them: movement and vibration mark
/// something the member just did (or a count that changed because of it),
/// never decoration. With reduce motion on, the icon, colour or number still
/// changes, without the movement.

/// Light vibrations, in one place so the app speaks with one touch. The
/// phone's own setting for touch feedback decides whether they are felt.
abstract final class KHaptics {
  /// A tap that kept something: a like, a queued message.
  static void tap() => HapticFeedback.lightImpact();

  /// Passing a mark while dragging, or landing on a step.
  static void tick() => HapticFeedback.selectionClick();
}

/// Pops [child] once (a small overshoot) when [value] changes to something
/// that [when] accepts. Never on the first build, so a screen that opens on
/// a liked message sits still.
class KPop<T> extends StatefulWidget {
  const KPop({super.key, required this.value, this.when, required this.child});

  final T value;

  /// Which changes pop; null pops on every one.
  final bool Function(T before, T after)? when;
  final Widget child;

  @override
  State<KPop<T>> createState() => _KPopState<T>();
}

class _KPopState<T> extends State<KPop<T>> with SingleTickerProviderStateMixin {
  late final AnimationController _pop = AnimationController(
    vsync: this,
    duration: KMotion.pop,
    value: 1,
  );
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 0.82,
        end: 1.16,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 55,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.16,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 45,
    ),
  ]).animate(_pop);

  @override
  void didUpdateWidget(KPop<T> old) {
    super.didUpdateWidget(old);
    if (old.value == widget.value) return;
    if (!(widget.when?.call(old.value, widget.value) ?? true)) return;
    if (MediaQuery.disableAnimationsOf(context)) return;
    _pop.forward(from: 0);
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ScaleTransition(scale: _scale, child: widget.child);
}

/// Swaps one small glyph for another: the new one pops in, and the old one
/// shrinks away, or drops when it is keyed [drops] (the download arrow).
/// Give each glyph its own key.
class KSwapGlyph extends StatelessWidget {
  const KSwapGlyph({super.key, required this.child});

  /// The key of a glyph that leaves downwards.
  static const Key drops = ValueKey('glyph-drops');

  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : KMotion.pop,
    switchInCurve: Curves.easeOutBack,
    switchOutCurve: Curves.easeIn,
    transitionBuilder: (child, animation) => child.key == drops
        ? FadeTransition(
            // easeOutBack runs past 1, which an opacity may not.
            opacity: animation.drive(_clamped),
            child: SlideTransition(
              position: animation.drive(
                Tween(begin: const Offset(0, 0.7), end: Offset.zero),
              ),
              child: child,
            ),
          )
        : ScaleTransition(scale: animation, child: child),
    child: child,
  );

  static final Animatable<double> _clamped = Animatable.fromCallback(
    (v) => v.clamp(0.0, 1.0),
  );
}

/// Text whose new value rolls in from below as the old one leaves, for a
/// number that changes while the member is choosing.
class KRollingText extends StatelessWidget {
  const KRollingText(this.text, {super.key, this.style, this.textAlign});

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    // No clip: a line height of 1 would lose the tails of g and y, and the
    // fade hides the little it travels.
    return AnimatedSwitcher(
      duration: still ? Duration.zero : KMotion.fast,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: animation.drive(
            Tween(begin: const Offset(0, 0.6), end: Offset.zero),
          ),
          child: child,
        ),
      ),
      child: Text(
        text,
        key: ValueKey(text),
        maxLines: 1,
        overflow: TextOverflow.visible,
        softWrap: false,
        textAlign: textAlign,
        style: style,
      ),
    );
  }
}

/// The play or pause icon. On a change one shape turns into the other: the
/// triangle's two halves become the two bars.
class KPlayPauseIcon extends StatefulWidget {
  const KPlayPauseIcon({
    super.key,
    required this.playing,
    required this.size,
    required this.color,
  });

  /// Playing shows Pause.
  final bool playing;
  final double size;
  final Color color;

  @override
  State<KPlayPauseIcon> createState() => _KPlayPauseIconState();
}

class _KPlayPauseIconState extends State<KPlayPauseIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(
    vsync: this,
    duration: KMotion.fast,
    value: widget.playing ? 1 : 0,
  );

  @override
  void didUpdateWidget(KPlayPauseIcon old) {
    super.didUpdateWidget(old);
    if (old.playing == widget.playing) return;
    final to = widget.playing ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _turn.value = to;
    } else {
      _turn.animateTo(to, curve: Curves.easeInOut);
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _turn,
    // At rest it is the icon itself; only the change is drawn.
    builder: (context, _) => _turn.isAnimating
        ? CustomPaint(
            size: Size.square(widget.size),
            painter: _PlayPausePainter(_turn.value, widget.color),
          )
        : KIcon(
            widget.playing ? KIcons.pause : KIcons.play,
            size: widget.size,
            color: widget.color,
          ),
  );
}

class _PlayPausePainter extends CustomPainter {
  const _PlayPausePainter(this.t, this.color);

  /// 0 is Play, 1 is Pause.
  final double t;
  final Color color;

  // On the icons' 24 grid: play.svg cut down its middle, and pause.svg's two
  // bars, corner by corner.
  static const _playLeft = [(6.0, 3.0), (13.0, 7.5), (13.0, 16.5), (6.0, 21.0)];
  static const _playRight = [
    (13.0, 7.5),
    (20.0, 12.0),
    (20.0, 12.0),
    (13.0, 16.5),
  ];
  static const _pauseLeft = [
    (6.0, 4.0),
    (10.0, 4.0),
    (10.0, 20.0),
    (6.0, 20.0),
  ];
  static const _pauseRight = [
    (14.0, 4.0),
    (18.0, 4.0),
    (18.0, 20.0),
    (14.0, 20.0),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final fill = Paint()..color = color;
    final edge = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..strokeJoin = StrokeJoin.round;
    for (final (from, to) in [
      (_playLeft, _pauseLeft),
      (_playRight, _pauseRight),
    ]) {
      final path = Path()
        ..addPolygon([
          for (var i = 0; i < from.length; i++)
            Offset(
              lerpDouble(from[i].$1, to[i].$1, t)!,
              lerpDouble(from[i].$2, to[i].$2, t)!,
            ),
        ], true);
      canvas
        ..drawPath(path, fill)
        ..drawPath(path, edge);
    }
  }

  @override
  bool shouldRepaint(_PlayPausePainter old) => old.t != t || old.color != color;
}

/// Leans [child] towards [direction] (−1 back, 1 forward) for a moment each
/// time [KLeanController.lean] is called, for the time skips.
class KLean extends StatefulWidget {
  const KLean({
    super.key,
    required this.controller,
    required this.direction,
    required this.child,
  });

  final KLeanController controller;
  final int direction;
  final Widget child;

  @override
  State<KLean> createState() => _KLeanState();
}

/// Starts a [KLean].
class KLeanController extends ChangeNotifier {
  void lean() => notifyListeners();
}

class _KLeanState extends State<KLean> with SingleTickerProviderStateMixin {
  static const double _travel = 6;

  late final AnimationController _go = AnimationController(
    vsync: this,
    duration: KMotion.pop,
  );

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_lean);
  }

  void _lean() {
    if (MediaQuery.disableAnimationsOf(context)) return;
    _go.forward(from: 0);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_lean);
    _go.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _go,
    builder: (context, child) {
      final v = _go.isAnimating ? _go.value : 0.0;
      // Out quickly, back slowly.
      final out = v < 0.35
          ? Curves.easeOut.transform(v / 0.35)
          : 1 - Curves.easeInOut.transform((v - 0.35) / 0.65);
      return Transform.translate(
        offset: Offset(widget.direction * _travel * out, 0),
        child: child,
      );
    },
    child: widget.child,
  );
}
