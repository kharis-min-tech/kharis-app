import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:flutter/material.dart';

import 'package:kharis_app/ui/components/components.dart';

/// A friend's note on the message, for [SeekBar.friendNotes].
@immutable
class SeekBarFriendNote {
  const SeekBarFriendNote({
    required this.at,
    required this.name,
    required this.text,
  });

  final Duration at;

  /// Their first name.
  final String name;
  final String text;

  String get initial => name.trim().isEmpty ? '?' : name.trim()[0];
}

/// Player timeline scrubber.
///
/// A row of soundwave bars, as on Continue listening: bars up to the exact
/// `position / duration` fraction are in the primary colour, the rest in
/// surface2, and a round thumb marks the play head. [seed] gives each
/// message its own wave. Tap or drag anywhere to seek;
/// the thumb grows while dragging. Time labels sit below — elapsed on the
/// left, time remaining (`-m:ss`) on the right.
///
/// Until the engine reports a duration the timeline is inert: gestures are
/// ignored (a tap would otherwise compute 0:00 and throw the member back to
/// the start) and the unknown times read `--:--`.
///
/// [pins] mark the member's notes on this timeline: a small bead in the
/// highlight colour on the rail per note, so the moments they pinned are
/// visible while scrubbing. [friendNotes] light up the wave's bar at each
/// moment a friend wrote a note: full height, in the highlight colour.
/// Tapping (or hovering) a lit bar shows that note on a post-it above the
/// wave; tapping it again jumps there.
/// Positions must already be on the timeline this bar draws (the caller maps
/// audio-timeline notes onto a video timeline). See [pinCentres].
class SeekBar extends StatefulWidget {
  const SeekBar({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    this.pins = const <Duration>[],
    this.friendNotes = const <SeekBarFriendNote>[],
    this.seed = 0,
  });

  final Duration position;
  final Duration duration;
  final ValueChanged<Duration> onSeek;

  /// Note positions on this bar's timeline.
  final List<Duration> pins;

  /// Friends' notes on this message, on this bar's timeline: each a small
  /// avatar above the wave. Tapping one (or hovering it) shows the note on a
  /// post-it; tapping it again jumps there.
  final List<SeekBarFriendNote> friendNotes;

  /// Shapes the wave; the same message always draws the same one.
  final int seed;

  /// Height of the wave and its touch target.
  static const trackHeight = 64.0;

  /// How much taller than [KWaveformProgress] bars the wave is drawn.
  static const waveScale = 2.4;

  /// Radius of a pin's gold core.
  static const pinRadius = 3.0;

  /// Ring in the page colour around each pin, separating it from the solid
  /// played fill and the faint rail alike.
  static const pinHalo = 1.5;

  /// Full painted width of one pin, halo included. Pins closer than this
  /// would overlap, so they merge into one marker.
  static const pinWidth = 2 * (pinRadius + pinHalo);

  /// The x centre of every pin marker on a track [width] wide.
  ///
  /// Pins outside `[0, duration]` are dropped and nothing is placed while
  /// [duration] is unknown. Centres are clamped so a whole marker stays inside
  /// the track, then any marker closer than [pinWidth] to the one before it
  /// is merged into that one (which keeps the earliest position).
  @visibleForTesting
  static List<double> pinCentres(
    List<Duration> pins, {
    required Duration duration,
    required double width,
  }) {
    final total = duration.inMicroseconds;
    if (total <= 0 || width <= 0 || pins.isEmpty) return const <double>[];
    const half = pinWidth / 2;
    final lo = half < width / 2 ? half : width / 2;
    final hi = width - lo;
    final xs = [
      for (final pin in pins)
        if (pin >= Duration.zero && pin <= duration)
          pin.inMicroseconds * width / total,
    ]..sort();
    final centres = <double>[];
    for (final raw in xs) {
      final x = raw.clamp(lo, hi);
      if (centres.isEmpty || x - centres.last >= pinWidth) centres.add(x);
    }
    return centres;
  }

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  /// How close to a lit bar a tap must land to open its note.
  static const _reach = 14.0;
  static const Duration _showFor = Duration(seconds: 10);

  double? _dragFraction;

  /// The friend note on show, by index into [_friends].
  int? _open;
  Timer? _close;

  @override
  void dispose() {
    _close?.cancel();
    super.dispose();
  }

  /// Fraction (0.0–1.0) to display, accounting for a live drag.
  double get _fraction {
    if (_dragFraction != null) return _dragFraction!;
    final total = widget.duration.inMilliseconds;
    if (total <= 0) return 0.0;
    return (widget.position.inMilliseconds / total).clamp(0.0, 1.0);
  }

  Duration get _displayPosition {
    if (_dragFraction != null) return _durationAt(_dragFraction!);
    return widget.position;
  }

  Duration _durationAt(double f) =>
      Duration(milliseconds: (f * widget.duration.inMilliseconds).round());

  static String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    final mm = m.toString().padLeft(h > 0 ? 2 : 1, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }

  static double _fractionAt(double dx, double width) =>
      width <= 0 ? 0.0 : (dx / width).clamp(0.0, 1.0);

  bool get _known => widget.duration > Duration.zero;

  /// Friends' notes this bar can show: none until the duration is known.
  List<SeekBarFriendNote> get _friends => _known
      ? [
          for (final n in widget.friendNotes)
            if (n.at >= Duration.zero && n.at <= widget.duration) n,
        ]
      : const <SeekBarFriendNote>[];

  double _xOf(Duration at, double width) =>
      at.inMicroseconds / widget.duration.inMicroseconds * width;

  /// The friend note whose lit bar is nearest [dx], if one is within reach.
  int? _friendAt(double dx, double width) {
    int? best;
    var bestGap = _reach;
    for (final (i, n) in _friends.indexed) {
      final gap = (_xOf(n.at, width) - dx).abs();
      if (gap <= bestGap) {
        best = i;
        bestGap = gap;
      }
    }
    return best;
  }

  void _show(int i) {
    _close?.cancel();
    if (_open != i) setState(() => _open = i);
    _close = Timer(_showFor, () {
      if (mounted) setState(() => _open = null);
    });
  }

  void _hide() {
    _close?.cancel();
    if (_open != null) setState(() => _open = null);
  }

  void _tapAt(double dx, double width) {
    final friend = _friendAt(dx, width);
    if (friend == null) {
      // With a note open, a tap elsewhere only closes it.
      if (_open != null) return _hide();
      widget.onSeek(_durationAt(_fractionAt(dx, width)));
    } else if (_open == friend) {
      _hide();
      widget.onSeek(_friends[friend].at);
    } else {
      _show(friend);
    }
  }

  /// Whether dragging from [from] to [to] passes a note, the member's or a
  /// friend's: felt as a tick, so a note can be found without looking.
  bool _crossesNote(double? from, double to) {
    if (from == null || from == to) return false;
    final a = _durationAt(from < to ? from : to);
    final b = _durationAt(from < to ? to : from);
    bool between(Duration at) => at > a && at <= b;
    return widget.pins.any(between) || _friends.any((n) => between(n.at));
  }

  /// Notes this bar actually marks: none until the duration is known, and
  /// never one outside the timeline. Counted before merging, so the spoken
  /// count matches the member's notes, not the painted beads.
  int get _pinCount {
    if (!_known) return 0;
    var count = 0;
    for (final pin in widget.pins) {
      if (pin >= Duration.zero && pin <= widget.duration) count++;
    }
    return count;
  }

  String get _label {
    final count = _pinCount;
    final friends = _friends.length;
    final parts = [
      'Playback position',
      if (count > 0) '$count ${count == 1 ? 'note' : 'notes'} on this message',
      if (friends > 0)
        '$friends ${friends == 1 ? 'note' : 'notes'} from friends',
    ];
    return parts.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.k;
    final timeStyle = KharisText.caption.copyWith(color: colors.muted);

    final known = _known;
    final elapsed = _displayPosition;
    final remaining = widget.duration > elapsed
        ? widget.duration - elapsed
        : Duration.zero;
    final friends = _friends;
    final open = _open != null && _open! < friends.length ? _open : null;

    final track = LayoutBuilder(
      builder: (_, constraints) {
        final width = constraints.maxWidth;
        final paint = SizedBox(
          height: SeekBar.trackHeight,
          width: width,
          child: CustomPaint(
            painter: _TimelinePainter(
              fraction: _fraction,
              dragging: _dragFraction != null,
              showThumb: known,
              played: colors.primary,
              rail: colors.surface2,
              pins: SeekBar.pinCentres(
                widget.pins,
                duration: widget.duration,
                width: width,
              ),
              pin: colors.highlight,
              pinHalo: colors.bg,
              seed: widget.seed,
              lit: [for (final n in friends) _xOf(n.at, width)],
              outline: colors.muted.withValues(alpha: 0.35),
              open: open,
            ),
          ),
        );
        if (!known) return paint;

        return Stack(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => _tapAt(d.localPosition.dx, width),
              onHorizontalDragStart: (d) => setState(() {
                _open = null;
                _dragFraction = _fractionAt(d.localPosition.dx, width);
              }),
              onHorizontalDragUpdate: (d) {
                final to = _fractionAt(d.localPosition.dx, width);
                if (_crossesNote(_dragFraction, to)) KHaptics.tick();
                setState(() => _dragFraction = to);
              },
              onHorizontalDragEnd: (_) {
                final f = _dragFraction;
                if (f != null) widget.onSeek(_durationAt(f));
                setState(() => _dragFraction = null);
              },
              onHorizontalDragCancel: () =>
                  setState(() => _dragFraction = null),
              child: paint,
            ),
            // Spoken targets for the outlined bars.
            for (final (i, n) in friends.indexed)
              Positioned(
                left: _xOf(n.at, width) - _reach,
                top: 0,
                width: 2 * _reach,
                height: SeekBar.trackHeight,
                child: Semantics(
                  button: true,
                  label:
                      '${n.name}\u2019s note at ${_fmt(n.at)}. '
                      '${open == i ? 'Showing. Tap again to jump there' : 'Tap to read it'}',
                  onTap: () => _tapAt(_xOf(n.at, width), width),
                  child: const SizedBox.expand(),
                ),
              ),
          ],
        );
      },
    );

    // Notes take turns: the first above the wave, the next below, and so on.
    // The space opens when one shows, so nothing above or below is covered.
    Widget noteArea({required bool above}) {
      final show = open != null && open.isEven == above;
      return AnimatedSize(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        alignment: above ? Alignment.bottomCenter : Alignment.topCenter,
        child: show
            ? _FriendNoteCard(
                key: ValueKey('seek-friend-note-$open'),
                note: friends[open],
                time: _fmt(friends[open].at),
                fraction:
                    friends[open].at.inMicroseconds /
                    widget.duration.inMicroseconds,
                above: above,
                tilt: open % 4 < 2 ? -0.03 : 0.03,
                onTap: () {
                  final at = friends[open].at;
                  _hide();
                  widget.onSeek(at);
                },
                // Reading a long note: each scroll gives it longer.
                onScroll: () => _show(open),
              )
            : const SizedBox(width: double.infinity),
      );
    }

    return Semantics(
      slider: true,
      enabled: known,
      label: _label,
      value: known ? '${_fmt(elapsed)} of ${_fmt(widget.duration)}' : null,
      child: TapRegion(
        // A tap anywhere off the wave closes an open note.
        onTapOutside: _open == null ? null : (_) => _hide(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (friends.isNotEmpty) noteArea(above: true),
            track,
            if (friends.isNotEmpty) noteArea(above: false),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  known || elapsed > Duration.zero ? _fmt(elapsed) : _unknown,
                  style: timeStyle,
                ),
                Text(
                  known ? '-${_fmt(remaining)}' : _unknown,
                  style: timeStyle,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static const _unknown = '--:--';
}

/// Soundwave bars across the width, played ones up to [fraction] in the
/// played colour, the bar at each friend's note [lit] full height and
/// ringed in the played colour once passed and [outline] before (the
/// [open] one with a soft glow), a gold bead per note
/// pin, round thumb at the head (drawn last, so it rides over a pin it
/// reaches).
class _TimelinePainter extends CustomPainter {
  const _TimelinePainter({
    required this.fraction,
    required this.dragging,
    required this.showThumb,
    required this.played,
    required this.rail,
    required this.pins,
    required this.pin,
    required this.pinHalo,
    required this.seed,
    this.lit = const [],
    required this.outline,
    this.open,
  });

  final double fraction;
  final bool dragging;

  /// Hidden while the duration is unknown, so the inert rail does not look
  /// draggable.
  final bool showThumb;
  final Color played;
  final Color rail;

  /// Pin centres along the track, from [SeekBar.pinCentres].
  final List<double> pins;
  final Color pin;
  final Color pinHalo;
  final int seed;

  /// Where friends wrote notes, as x along the track.
  final List<double> lit;
  final Color outline;

  /// The lit bar whose note is showing, by index into [lit].
  final int? open;

  static const _barWidth = 3.0;
  static const _barGap = 2.0;
  static const _litWidth = 4.0;
  static const _thumbRadius = 6.0;
  static const _thumbRadiusDragging = 8.0;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    const radius = Radius.circular(_barWidth / 2);
    final headX = fraction * size.width;

    final fill = Paint()..color = played;
    final unplayed = Paint()..color = rail;
    const step = _barWidth + _barGap;
    final bars = ((size.width + _barGap) / step).floor();
    // Spread the bars so the wave runs the whole width.
    final spread = bars > 1 ? (size.width - _barWidth) / (bars - 1) : 0.0;

    // The bar nearest each friend's note, lit instead of drawn plain.
    final litBars = <int, int>{
      for (final (n, x) in lit.indexed)
        if (spread > 0)
          ((x - _barWidth / 2) / spread).round().clamp(0, bars - 1): n,
    };

    for (var i = 0; i < bars; i++) {
      final left = i * spread;
      final note = litBars[i];
      if (note != null) {
        // Full height, in the bar's own colour, ringed in purple. The one
        // whose note is showing glows.
        final centre = left + _barWidth / 2;
        final half = size.height / 2 - 8;
        final bar = RRect.fromLTRBR(
          centre - _litWidth / 2,
          cy - half,
          centre + _litWidth / 2,
          cy + half,
          const Radius.circular(_litWidth / 2),
        );
        final ring = bar.inflate(note == open ? 3.5 : 2.5);
        // Ringed in the played colour once playback has passed it, grey
        // before.
        final passed = centre <= headX;
        final edge = passed ? played : outline;
        if (note == open) {
          canvas.drawRRect(
            ring.inflate(3),
            Paint()..color = edge.withValues(alpha: 0.18),
          );
        }
        canvas
          ..drawRRect(bar, passed ? fill : unplayed)
          ..drawRRect(
            ring,
            Paint()
              ..color = edge
              ..style = PaintingStyle.stroke
              ..strokeWidth = note == open ? 2 : 1.4,
          );
        continue;
      }
      final half = KWaveformProgress.barHeight(i, seed) * SeekBar.waveScale / 2;
      canvas.drawRRect(
        RRect.fromLTRBR(left, cy - half, left + _barWidth, cy + half, radius),
        left + _barWidth / 2 <= headX ? fill : unplayed,
      );
    }

    if (pins.isNotEmpty) {
      final halo = Paint()..color = pinHalo;
      final core = Paint()..color = pin;
      for (final x in pins) {
        final centre = Offset(x, cy);
        canvas
          ..drawCircle(centre, SeekBar.pinRadius + SeekBar.pinHalo, halo)
          ..drawCircle(centre, SeekBar.pinRadius, core);
      }
    }

    if (!showThumb) return;
    canvas.drawCircle(
      Offset(headX, cy),
      dragging ? _thumbRadiusDragging : _thumbRadius,
      fill,
    );
  }

  @override
  bool shouldRepaint(_TimelinePainter old) =>
      old.fraction != fraction ||
      old.seed != seed ||
      old.dragging != dragging ||
      old.showThumb != showThumb ||
      old.played != played ||
      old.rail != rail ||
      old.pin != pin ||
      old.pinHalo != pinHalo ||
      old.open != open ||
      old.outline != outline ||
      !listEquals(old.pins, pins) ||
      !listEquals(old.lit, lit);
}

/// A friend's note on a post-it, joined to its bar by a pencil line: above
/// the wave (the line drops to it) or below (the line rises to it).
class _FriendNoteCard extends StatelessWidget {
  const _FriendNoteCard({
    super.key,
    required this.note,
    required this.time,
    required this.fraction,
    required this.above,
    required this.tilt,
    required this.onTap,
    required this.onScroll,
  });

  final SeekBarFriendNote note;

  /// Told when the member scrolls the note's text.
  final VoidCallback onScroll;

  /// Jumps to the note's moment.
  final VoidCallback onTap;
  final String time;

  /// Where along the wave its bar is, from 0 to 1.
  final double fraction;
  final bool above;
  final double tilt;

  static const double _width = 210;
  static const double _line = 30;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final x = fraction * width;
        final left = (x - _width / 2).clamp(
          0.0,
          (width - _width).clamp(0.0, double.infinity),
        );
        final noteEnd = left + _width / 2 + (x < left + _width / 2 ? -30 : 30);
        final postIt = Padding(
          padding: EdgeInsets.only(
            left: left,
            top: above ? KSpace.md : 0,
            bottom: above ? 0 : KSpace.md,
          ),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.9, end: 1),
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutBack,
              builder: (context, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: KPostItNote(
                key: const Key('seek-friend-postit'),
                alt: true,
                width: _width,
                maxLines: 3,
                angle: tilt,
                label: '${note.name} \u00b7 $time \u00b7 tap to jump',
                text: note.text,
                onTap: onTap,
                onScroll: onScroll,
              ),
            ),
          ),
        );
        final line = SizedBox(
          height: _line,
          width: width,
          child: CustomPaint(
            painter: KSketchLinePainter(
              from: Offset(noteEnd, above ? 0 : _line),
              to: Offset(x, above ? _line - 2 : 2),
              color: k.muted.withValues(alpha: 0.4),
              seed: note.at.inSeconds,
            ),
          ),
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: above
              ? [postIt, IgnorePointer(child: line)]
              : [IgnorePointer(child: line), postIt],
        );
      },
    );
  }
}
