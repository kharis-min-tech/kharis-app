import 'package:flutter/material.dart';

import '../../theme/kharis_theme.dart';
import 'k_sketch.dart';
import 'k_waveform.dart';

/// One pinned moment on [KNoteTimeline].
@immutable
class KNoteMoment {
  const KNoteMoment({required this.at, required this.text, this.label});

  /// Where in the message it was pinned.
  final Duration at;

  /// What was written there.
  final String text;

  /// Shown above the text, for example "12:34". Defaults to the time.
  final String? label;
}

/// The message as a soundwave with a pin at each moment a note marks, and a
/// hand-drawn line from the chosen pin up to a post-it (or a notepad page)
/// holding that note. The bar at each moment is lit: full height, in the
/// highlight colour. Tapping a lit bar chooses it; tapping the note calls
/// [onSeek] with its moment. With no moments, the post-it says [emptyHint] and points at the
/// play head (or the start).
class KNoteTimeline extends StatefulWidget {
  const KNoteTimeline({
    super.key,
    required this.moments,
    required this.length,
    required this.emptyHint,
    this.position,
    this.onSeek,
    this.seed = 0,
    this.notepad = false,
    this.height = defaultHeight,
  });

  final List<KNoteMoment> moments;

  /// How long the message is, so moments sit in proportion along the wave.
  final Duration length;

  /// Where playback is, when this message is playing.
  final Duration? position;
  final String emptyHint;
  final ValueChanged<Duration>? onSeek;

  /// Shapes the wave, as on the player.
  final int seed;

  /// Draws the note on a notepad page instead of a post-it.
  final bool notepad;

  final double height;

  static const double defaultHeight = 210;

  @override
  State<KNoteTimeline> createState() => _KNoteTimelineState();
}

class _KNoteTimelineState extends State<KNoteTimeline>
    with SingleTickerProviderStateMixin {
  static const double _waveHeight = 60;
  static const double _noteTop = 10;

  double get _noteWidth => widget.notepad ? 212 : 196;
  double get _noteHeight => widget.notepad ? 104 : 96;

  late final AnimationController _draw = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );

  int _selected = 0;

  List<KNoteMoment> get _sorted =>
      [...widget.moments]..sort((a, b) => a.at.compareTo(b.at));

  @override
  void initState() {
    super.initState();
    _selected = _sorted.isEmpty ? 0 : _sorted.length - 1;
    _draw.forward();
  }

  @override
  void didUpdateWidget(KNoteTimeline old) {
    super.didUpdateWidget(old);
    if (old.moments.length != widget.moments.length) {
      // A new moment was pinned: show it.
      _selected = _sorted.isEmpty ? 0 : _sorted.length - 1;
      _redraw();
    }
  }

  void _redraw() {
    if (!mounted) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _draw.value = 1;
    } else {
      _draw.forward(from: 0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _draw.value = 1;
  }

  @override
  void dispose() {
    _draw.dispose();
    super.dispose();
  }

  double _fractionOf(Duration at) {
    final total = widget.length.inMilliseconds;
    if (total <= 0) return 0;
    return (at.inMilliseconds / total).clamp(0.0, 1.0);
  }

  void _choose(int i) {
    if (i == _selected) return;
    setState(() => _selected = i);
    _redraw();
  }

  static String _time(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final moments = _sorted;
    final selected = moments.isEmpty
        ? null
        : moments[_selected.clamp(0, moments.length - 1)];
    final played = widget.position == null
        ? 0.0
        : _fractionOf(widget.position!);

    return SizedBox(
      height: widget.height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final waveTop = widget.height - _waveHeight;
          final pinXs = [for (final m in moments) _fractionOf(m.at) * width];
          final targetX = selected == null
              ? played * width
              : pinXs[_selected.clamp(0, moments.length - 1)];
          // The post-it leans away from the pin so the line has room to swing.
          final noteLeft =
              (targetX < width / 2 ? targetX + 24 : targetX - _noteWidth - 24)
                  .clamp(0.0, (width - _noteWidth).clamp(0.0, double.infinity));
          final from = Offset(
            noteLeft + (targetX < width / 2 ? 26.0 : _noteWidth - 26),
            _noteTop + _noteHeight - 6,
          );
          final to = Offset(targetX, waveTop + 2);
          // Fewer lines as text grows, so the note stays clear of the wave.
          final lines = MediaQuery.textScalerOf(context).scale(10) > 11.5
              ? 2
              : 3;
          final label = selected == null
              ? null
              : (selected.label ?? _time(selected.at));
          final text = selected == null
              ? widget.emptyHint
              : (selected.text.isEmpty ? 'Pinned moment' : selected.text);
          final onTap = selected == null || widget.onSeek == null
              ? null
              : () => widget.onSeek!(selected.at);

          return Stack(
            clipBehavior: Clip.none,
            children: [
              // The wave, with the pins.
              Positioned(
                left: 0,
                right: 0,
                top: waveTop,
                height: _waveHeight,
                child: ExcludeSemantics(
                  child: CustomPaint(
                    painter: _WavePainter(
                      seed: widget.seed,
                      played: played,
                      playedColor: k.primary,
                      rail: k.surface2,
                      pins: pinXs,
                      selected: selected == null ? -1 : _selected,
                      lit: k.highlight,
                      glow: k.highlightTint,
                    ),
                  ),
                ),
              ),
              // Tap targets for the pins.
              for (final (i, x) in pinXs.indexed)
                Positioned(
                  left: x - 18,
                  top: waveTop - 4,
                  width: 36,
                  height: _waveHeight + 8,
                  child: Semantics(
                    button: true,
                    selected: i == _selected,
                    label: 'Note at ${_time(moments[i].at)}',
                    child: GestureDetector(
                      key: Key('note-timeline-pin-$i'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _choose(i),
                    ),
                  ),
                ),
              // The pencil line.
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _draw,
                    builder: (context, _) => CustomPaint(
                      painter: KSketchLinePainter(
                        from: from,
                        to: to,
                        color: k.muted,
                        progress: Curves.easeOutCubic.transform(_draw.value),
                        seed: _selected,
                      ),
                    ),
                  ),
                ),
              ),
              // The post-it.
              AnimatedPositioned(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                left: noteLeft,
                top: _noteTop,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 240),
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween(begin: 0.92, end: 1.0).animate(animation),
                      child: child,
                    ),
                  ),
                  child: SizedBox(
                    key: ValueKey(selected?.at ?? 'empty'),
                    width: _noteWidth,
                    height: _noteHeight,
                    // Large text may run the note past its space; it draws
                    // over the line rather than squeezing.
                    child: OverflowBox(
                      alignment: Alignment.topLeft,
                      maxHeight: double.infinity,
                      child: widget.notepad
                          ? KNotepadPaper(
                              key: const Key('note-timeline-postit'),
                              width: _noteWidth,
                              maxLines: lines,
                              angle: targetX < width / 2 ? 0.03 : -0.03,
                              label: label,
                              text: text,
                              onTap: onTap,
                            )
                          : KPostItNote(
                              key: const Key('note-timeline-postit'),
                              width: _noteWidth,
                              maxLines: lines,
                              angle: targetX < width / 2 ? -0.04 : 0.035,
                              label: label,
                              text: text,
                              onTap: onTap,
                            ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Soundwave bars, the played part in [playedColor]; the bar at each pin
/// lit full height in [lit], the chosen one on a soft [glow].
class _WavePainter extends CustomPainter {
  const _WavePainter({
    required this.seed,
    required this.played,
    required this.playedColor,
    required this.rail,
    required this.pins,
    required this.selected,
    required this.lit,
    required this.glow,
  });

  final int seed;
  final double played;
  final Color playedColor;
  final Color rail;
  final List<double> pins;
  final int selected;
  final Color lit;
  final Color glow;

  static const double _scale = 2.5;

  @override
  void paint(Canvas canvas, Size size) {
    const barWidth = 3.0;
    const litWidth = 4.5;
    const gap = 2.5;
    final cy = size.height / 2;
    final bars = ((size.width + gap) / (barWidth + gap)).floor();
    final spread = bars > 1 ? (size.width - barWidth) / (bars - 1) : 0.0;
    final litBars = <int, int>{
      for (final (n, x) in pins.indexed)
        if (spread > 0)
          ((x - barWidth / 2) / spread).round().clamp(0, bars - 1): n,
    };
    final fill = Paint()..color = playedColor;
    final rest = Paint()..color = rail;
    final litPaint = Paint()..color = lit;
    for (var i = 0; i < bars; i++) {
      final left = i * spread;
      final pin = litBars[i];
      if (pin != null) {
        final centre = left + barWidth / 2;
        if (pin == selected) {
          canvas.drawRRect(
            RRect.fromLTRBR(
              centre - 10,
              0,
              centre + 10,
              size.height,
              const Radius.circular(10),
            ),
            Paint()..color = glow,
          );
        }
        canvas.drawRRect(
          RRect.fromLTRBR(
            centre - litWidth / 2,
            3,
            centre + litWidth / 2,
            size.height - 3,
            const Radius.circular(litWidth / 2),
          ),
          litPaint,
        );
        continue;
      }
      final half = (KWaveformProgress.barHeight(i, seed) * _scale / 2).clamp(
        2.0,
        size.height / 2 - 6,
      );
      canvas.drawRRect(
        RRect.fromLTRBR(
          left,
          cy - half,
          left + barWidth,
          cy + half,
          const Radius.circular(barWidth / 2),
        ),
        left / size.width < played ? fill : rest,
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.seed != seed ||
      old.played != played ||
      old.selected != selected ||
      old.playedColor != playedColor ||
      old.rail != rail ||
      old.lit != lit ||
      old.glow != glow ||
      old.pins.length != pins.length ||
      !_same(old.pins, pins);

  static bool _same(List<double> a, List<double> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
