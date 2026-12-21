import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' show PlayerState, ProcessingState;
import 'package:webview_flutter/webview_flutter.dart';

import 'package:kharis_app/features/home/data/moment_preview_player.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/features/home/presentation/screens/moments_viewer_screen.dart';
import 'package:kharis_app/shared/providers/moments_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import 'home_branch_news.dart';

export 'package:kharis_app/features/home/data/moment_preview_player.dart'
    show debugMomentsAutoPreview;

/// How many of the newest shorts Home lists.
const int kHomeMomentsCount = 10;

/// How long each short is previewed before the carousel moves to the next.
const Duration kMomentPreview = Duration(seconds: 8);

/// The carousel's move to the next short.
const Duration _glide = Duration(milliseconds: 400);

/// "0:52".
String _length(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// "Moments": the church's newest shorts as tall tiles; a tap plays one in
/// the app's video player. Each short in turn is previewed for
/// [kMomentPreview], moving where the app can play it (see
/// [MomentPreviewPlayer]), then the carousel moves to the next; touching it
/// holds the preview, and it pauses while Moments is scrolled out of view or
/// anything covers Home. It is muted until the member taps its sound
/// button; sound then stays on, short to short, until Moments leaves the
/// screen, a message starts playing or the member mutes it again. Renders
/// nothing while there are none, and when they could not be loaded.
class HomeMoments extends ConsumerStatefulWidget {
  const HomeMoments({super.key, this.padding = EdgeInsets.zero});

  /// Around the whole section; the carousel itself runs edge to edge.
  final EdgeInsetsGeometry padding;

  @override
  ConsumerState<HomeMoments> createState() => _HomeMomentsState();
}

class _HomeMomentsState extends ConsumerState<HomeMoments>
    with SingleTickerProviderStateMixin {
  late final AnimationController _preview = AnimationController(
    vsync: this,
    duration: kMomentPreview,
  )..addStatusListener(_onPreviewStatus);
  final ScrollController _scroll = ScrollController();

  /// The short being previewed.
  int _current = 0;
  List<String> _ids = const [];
  MomentPreviewPlayer? _player;

  /// Checks again while something covers Home.
  Timer? _wait;
  int _count = 0;
  double _step = 0;
  bool _touching = false;
  bool _reduceMotion = false;

  /// False while the widget is out of the tree, when a last scroll
  /// notification must not move anything.
  bool _active = true;

  /// Home's own (vertical) scroll, watched to tell when Moments is in view.
  ScrollPosition? _page;
  bool _inViewBefore = false;

  /// A message is playing in the mini player: the preview stays muted.
  bool _messagePlaying = false;
  StreamSubscription<PlayerState>? _message;

  /// The member turned the preview's sound on with its button. Off again
  /// when Moments leaves the screen, a message starts or they leave Home.
  bool _unmutedByMember = false;

  /// A short is playing in its tile (a finger on the carousel holds the
  /// timer, not the short).
  bool _showingShort = false;

  /// A preview is under way (held, not stopped, by a finger): the tile shows
  /// its bar and zoom.
  bool _running = false;

  void _setRunning(bool running, {bool rebuild = true}) {
    if (running == _running) return;
    _running = running;
    if (rebuild && mounted) setState(() {});
  }

  @override
  void deactivate() {
    _active = false;
    _unmutedByMember = false;
    // No rebuild while the tree is being taken apart.
    _pause(rebuild: false);
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _active = true;
    _restart();
  }

  /// The button: mutes the preview, or turns its sound back on. Sound on
  /// over a playing message pauses the message, so the two never talk at
  /// once.
  void _toggleSound() {
    final player = _player;
    if (player == null) return;
    if (player.soundOn.value) {
      _unmutedByMember = false;
    } else {
      _unmutedByMember = true;
      if (_messagePlaying) {
        _messagePlaying = false;
        unawaited(ref.read(audioPlayerServiceProvider).pause());
      }
    }
    _syncSound();
  }

  /// Sound only once the member asks for it, while a short plays in view
  /// and no message is playing.
  void _syncSound() {
    final player = _player;
    if (player == null || !mounted) return;
    final on =
        _showingShort && _inView() && !_messagePlaying && _unmutedByMember;
    if (on != player.soundOn.value) player.setSound(on: on);
  }

  void _onMessageState(PlayerState state) {
    final playing =
        state.playing && state.processingState != ProcessingState.completed;
    if (playing == _messagePlaying) return;
    _messagePlaying = playing;
    // A message started: the preview goes back to muted.
    if (playing) _unmutedByMember = false;
    _syncSound();
  }

  /// At least half of Moments is on screen.
  bool _inView() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached) return false;
    // Mid-transition (a page rising, a tab sliding) an ancestor may not be
    // laid out yet this frame; measuring through it asserts. Not yet laid
    // out counts as not in view.
    for (RenderObject? node = box; node != null; node = node.parent) {
      if (node is RenderBox && !node.hasSize) return false;
    }
    final top = box.localToGlobal(Offset.zero).dy;
    final height = box.size.height;
    final screen = MediaQuery.sizeOf(context).height;
    final seen = math.min(top + height, screen) - math.max(top, 0);
    return seen >= height / 2;
  }

  /// Home scrolled: start the preview as Moments comes into view, pause and
  /// mute it as it leaves.
  void _onPageScroll() {
    // The offset changes before the page is laid out there: measure after.
    if (_viewCheckQueued) return;
    _viewCheckQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _viewCheckQueued = false;
      _checkView();
    });
  }

  bool _viewCheckQueued = false;

  void _checkView() {
    if (!mounted || !_active) return;
    final inView = _inView();
    if (inView == _inViewBefore) return;
    _inViewBefore = inView;
    // Scrolled away: muted again when it comes back.
    if (!inView) _unmutedByMember = false;
    _restart();
  }

  /// The video or its sound changed: update the tile.
  void _onShowing() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _page?.removeListener(_onPageScroll);
    unawaited(_message?.cancel());
    _player?.showing.removeListener(_onShowing);
    _player?.soundOn.removeListener(_onShowing);
    _wait?.cancel();
    _preview.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool get _enabled =>
      debugMomentsAutoPreview && _active && _count > 1 && !_reduceMotion;

  void _onPreviewStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted) return;
    setState(() => _current = (_current + 1) % _count);
    if (_scroll.hasClients) {
      final position = _scroll.position;
      unawaited(
        _scroll.animateTo(
          (_current * _step).clamp(0, position.maxScrollExtent),
          duration: _glide,
          curve: Curves.easeOutCubic,
        ),
      );
    }
    _restart();
  }

  /// Moments can be seen: Home is the screen in front (its tab is showing
  /// and nothing is pushed over it, in its tab or over the whole shell, as
  /// the full player is) and Moments is scrolled into view.
  bool _onScreen() => _homeInFront() && _inView();

  bool _homeInFront() {
    if (!mounted || !_active || !TickerMode.valuesOf(context).enabled) {
      return false;
    }
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    final tab = Navigator.maybeOf(context);
    if (tab == null) return true;
    return ModalRoute.of(tab.context)?.isCurrent ?? true;
  }

  void _pause({bool rebuild = true}) {
    _showingShort = false;
    _setRunning(false, rebuild: rebuild);
    _wait?.cancel();
    _preview.stop();
    _player?.stop();
  }

  void _restart() {
    _wait?.cancel();
    if (mounted && _active) _inViewBefore = _inView();
    if (!_enabled) {
      _pause();
      return;
    }
    // A finger on the carousel holds the timer; the short keeps playing.
    if (_touching) {
      _preview.stop();
      return;
    }
    if (!_onScreen()) {
      _pause();
      // Coming back into view is caught by _onPageScroll; a screen closing
      // over Home is not, so check again.
      if (!_homeInFront()) {
        _wait = Timer(const Duration(seconds: 1), _restart);
      }
      return;
    }
    _preview.forward(from: 0);
    _setRunning(true);
    if (_current < _ids.length) {
      _player?.show(_ids[_current]);
      _showingShort = _player != null;
    }
    _syncSound();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final page = Scrollable.maybeOf(context)?.position;
    if (!identical(page, _page)) {
      _page?.removeListener(_onPageScroll);
      page?.addListener(_onPageScroll);
      _page = page;
    }
    // Another tab, or a screen pushed over Home in its tab.
    if (_enabled && (_preview.isAnimating != _onScreen())) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _restart();
      });
    }
  }

  /// A finger lifted: a scroll still moving resumes when it ends.
  void _release() {
    _touching = false;
    final moving =
        _scroll.hasClients && _scroll.position.isScrollingNotifier.value;
    if (!moving) _resumeFromScroll();
  }

  /// After the member scrolls, the preview carries on from the tile they
  /// left first in view.
  void _resumeFromScroll() {
    if (!_active) return;
    if (_step > 0 && _scroll.hasClients) {
      final first = (_scroll.offset / _step).round();
      setState(() => _current = first.clamp(0, _count - 1));
    }
    _restart();
  }

  /// Opens [moment] full screen; swiping walks the other [shown] shorts.
  void _play(Moment moment, List<Moment> shown) {
    _pause();
    // Picks up again once the full player is closed.
    _wait = Timer(const Duration(seconds: 1), _restart);
    _launch(moment, shown);
  }

  void _launch(Moment moment, List<Moment> shown) => unawaited(
    // Root navigator: full screen, over the tab shell and its nav.
    Navigator.of(context, rootNavigator: true).push(
      // Rises over Home like the player; a pull down from the first moment
      // closes it (the moments themselves page up and down).
      KRisingRoute<void>(
        builder: (_) => MomentsViewerScreen(
          moments: shown,
          initialIndex: shown.indexOf(moment),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(momentsProvider);
    final moments = async.valueOrNull;
    if (moments == null) {
      if (async.hasError) return const SizedBox.shrink();
    } else if (moments.isEmpty) {
      return const SizedBox.shrink();
    }
    final shown = moments?.take(kHomeMomentsCount).toList();

    final k = context.k;
    final width = homeCarouselItemWidth(context, gap: KSpace.lg, perView: 2);
    _step = width + KSpace.lg;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion != _reduceMotion) {
      _reduceMotion = reduceMotion;
      _count = -1; // re-check below
    }
    final count = shown?.length ?? 0;
    _ids = [for (final m in shown ?? const <Moment>[]) m.videoId];
    final player = ref.watch(momentPreviewPlayerProvider);
    if (!identical(player, _player)) {
      _player?.showing.removeListener(_onShowing);
      _player?.soundOn.removeListener(_onShowing);
      player?.showing.addListener(_onShowing);
      player?.soundOn.addListener(_onShowing);
      _player = player;
      unawaited(_message?.cancel());
      _message = player == null
          ? null
          : ref
                .read(audioPlayerServiceProvider)
                .playerStateStream
                .listen(_onMessageState);
    }
    if (count != _count) {
      _count = count;
      if (_current >= count) _current = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_enabled) {
          if (!_preview.isAnimating) _restart();
        } else {
          _pause();
        }
      });
    }
    final previewing = _enabled && _running;

    return Padding(
      key: const Key('home-moments'),
      padding: widget.padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'Moments',
                    style: KharisText.section.copyWith(color: k.text),
                  ),
                ),
                const SizedBox(height: KSpace.xxs),
                Text(
                  'Our latest shorts. Tap to watch, swipe for more.',
                  style: KharisText.meta.copyWith(color: k.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: KSpace.xl),
          Listener(
            onPointerDown: (_) {
              _touching = true;
              _preview.stop();
            },
            onPointerUp: (_) => _release(),
            onPointerCancel: (_) => _release(),
            child: NotificationListener<ScrollEndNotification>(
              onNotification: (_) {
                if (!_touching) _resumeFromScroll();
                return false;
              },
              child: SingleChildScrollView(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: KSpace.gutter),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: shown == null
                      ? [
                          for (var i = 0; i < 3; i++) ...[
                            if (i > 0) const SizedBox(width: KSpace.lg),
                            KSkeleton(
                              key: i == 0
                                  ? const Key('home-moments-loading')
                                  : null,
                              width: width,
                              height: width / KMediaAspect.short.ratio,
                            ),
                          ],
                        ]
                      : [
                          for (final (i, moment) in shown.indexed) ...[
                            if (i > 0) const SizedBox(width: KSpace.lg),
                            SizedBox(
                              width: width,
                              child: KMediaTile(
                                key: Key('home-moment-${moment.videoId}'),
                                title: moment.title,
                                image: CachedNetworkImageProvider(
                                  moment.thumbnailUrl,
                                ),
                                duration: moment.duration == null
                                    ? null
                                    : _length(moment.duration!),
                                aspect: KMediaAspect.short,
                                preview: previewing && i == _current
                                    ? _preview
                                    : null,
                                previewVideo:
                                    previewing &&
                                        i == _current &&
                                        player != null
                                    ? WebViewWidget(
                                        key: const Key('home-moment-video'),
                                        controller:
                                            player.controller.webViewController,
                                      )
                                    : null,
                                previewVideoShowing:
                                    player?.showing.value == moment.videoId,
                                previewSoundOn: player?.soundOn.value ?? false,
                                onPreviewSound: player == null
                                    ? null
                                    : _toggleSound,
                                onTap: () => _play(moment, shown),
                              ),
                            ),
                          ],
                        ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
