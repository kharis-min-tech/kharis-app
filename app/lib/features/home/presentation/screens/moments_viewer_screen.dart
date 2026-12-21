import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import 'package:kharis_app/features/home/data/moment_preview_player.dart';

import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/shared/providers/moments_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

/// Moments full screen, as Shorts are: one short fills the screen and plays
/// with sound, swiping up or down moves to the next or the previous, a tap
/// pauses or plays, and a short loops when it ends.
///
/// One YouTube player sits behind the pages and loads each short in turn;
/// every page shows its short's still, which clears once the swipe has
/// settled and the video is playing. The first time Moments is opened an
/// arrow shows that there is more above.
class MomentsViewerScreen extends ConsumerStatefulWidget {
  const MomentsViewerScreen({
    super.key,
    required this.moments,
    this.initialIndex = 0,
  });

  final List<Moment> moments;
  final int initialIndex;

  /// No YouTube engine (tests have no WebView); the stills still show.
  static bool debugDisableVideo = false;

  /// Preference set once the swipe-up hint has been shown.
  static const String swipeHintKey = 'moments_swipe_hint_seen';

  @override
  ConsumerState<MomentsViewerScreen> createState() =>
      _MomentsViewerScreenState();
}

class _MomentsViewerScreenState extends ConsumerState<MomentsViewerScreen>
    with SingleTickerProviderStateMixin {
  /// How long the swipe-up hint stays if the member does not swipe.
  static const Duration _hintFor = Duration(seconds: 5);

  late final PageController _pages = PageController(
    initialPage: widget.initialIndex,
  );
  late final AnimationController _bounce = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  YoutubePlayerController? _video;
  StreamSubscription<YoutubePlayerValue>? _videoValues;
  Timer? _hintTimer;

  late int _index = widget.initialIndex;
  bool _settled = true;
  /// Whether the short on screen has started playing. Once it has, its video
  /// stays on screen, paused or buffering, instead of the still.
  bool _started = false;
  bool _paused = false;
  bool _hint = false;

  Moment get _current => widget.moments[_index];

  @override
  void initState() {
    super.initState();
    // A message in the mini player stops: the short plays with sound.
    unawaited(ref.read(audioPlayerServiceProvider).pause());

    if (!MomentsViewerScreen.debugDisableVideo) {
      final video = YoutubePlayerController.fromVideoId(
        videoId: _current.videoId,
        autoPlay: true,
        params: const YoutubePlayerParams(
          showControls: false,
          showFullscreenButton: false,
          enableCaption: false,
          showVideoAnnotations: false,
          strictRelatedVideos: true,
          playsInline: true,
          // Taps pause and play through this screen, swipes move pages.
          pointerEvents: PointerEvents.none,
        ),
      );
      _video = video;
      _videoValues = video.stream.listen(_onVideo);
      // Shown as a plain WebView below the pages (see build), so this loads
      // the player page that the YoutubePlayer widget would have.
      // ignore: invalid_use_of_internal_member
      unawaited(video.init());
    }

    final cache = ref.read(cacheServiceProvider);
    final seen =
        cache.getPreference<Object?>(MomentsViewerScreen.swipeHintKey, null) ==
        true;
    if (!seen && widget.moments.length > 1) {
      _hint = true;
      cache.cachePreference(MomentsViewerScreen.swipeHintKey, true);
      _hintTimer = Timer(_hintFor, _hideHint);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Black behind the video while it loads, not the WebView's white.
    unawaited(
      _video?.webViewController
          .setBackgroundColor(context.k.ink)
          .catchError((Object _) {}),
    );
    if (_hint && !MediaQuery.disableAnimationsOf(context)) {
      if (!_bounce.isAnimating) unawaited(_bounce.repeat(reverse: true));
    } else {
      _bounce.stop();
    }
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    unawaited(_videoValues?.cancel());
    unawaited(_video?.close());
    _bounce.dispose();
    _pages.dispose();
    super.dispose();
  }

  void _onVideo(YoutubePlayerValue value) {
    final state = value.playerState;
    // Shorts loop.
    if (state == PlayerState.ended) {
      unawaited(_video?.seekTo(seconds: 0, allowSeekAhead: true));
      unawaited(_video?.playVideo());
      return;
    }
    if (state != PlayerState.playing) return;
    hideYoutubeCaptions(_video!);
    if (!_started && mounted) setState(() => _started = true);
  }

  void _hideHint() {
    _hintTimer?.cancel();
    if (!_hint || !mounted) return;
    _bounce.stop();
    setState(() => _hint = false);
  }

  void _onPage(int index) {
    _hideHint();
    setState(() {
      _index = index;
      _paused = false;
      _started = false;
    });
    unawaited(_video?.loadVideoById(videoId: widget.moments[index].videoId));
  }

  void _togglePause() {
    final video = _video;
    setState(() => _paused = !_paused);
    if (video == null) return;
    unawaited(_paused ? video.pauseVideo() : video.playVideo());
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final video = _video;
    final padding = MediaQuery.paddingOf(context);

    // Light status bar text over the video.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: k.ink,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // A plain WebView in this stack, not the YoutubePlayer widget: that
            // one draws the video in the app's top overlay, over the pages,
            // where it takes every swipe and hides the Back button.
            if (video != null)
              IgnorePointer(
                child: _ShortFrame(
                  child: WebViewWidget(controller: video.webViewController),
                ),
              ),
            NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n is ScrollStartNotification && _settled) {
                  setState(() => _settled = false);
                } else if (n is ScrollEndNotification && !_settled) {
                  setState(() => _settled = true);
                }
                return false;
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _togglePause,
                child: PageView.builder(
                  key: const Key('moments-viewer-pages'),
                  controller: _pages,
                  scrollDirection: Axis.vertical,
                  itemCount: widget.moments.length,
                  onPageChanged: _onPage,
                  itemBuilder: (context, i) => _ShortPage(
                    moment: widget.moments[i],
                    // The video shows through once it has started and the
                    // swipe has settled, and stays when paused; until then,
                    // and while moving, the still.
                    showStill: !(i == _index && _settled && _started),
                    bottomInset: padding.bottom,
                  ),
                ),
              ),
            ),
            if (_paused)
              IgnorePointer(
                child: Center(
                  child: DecoratedBox(
                    key: const Key('moments-viewer-paused'),
                    decoration: BoxDecoration(
                      color: k.scrim,
                      shape: BoxShape.circle,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(KSpace.lg),
                      child: KIcon(
                        KIcons.play,
                        size: KSize.iconLg,
                        color: k.onInk,
                      ),
                    ),
                  ),
                ),
              ),
            PositionedDirectional(
              start: KSpace.sm,
              top: padding.top + KSpace.xs,
              child: KIconButton(
                key: const Key('moments-viewer-back'),
                // Close, not Back: the viewer rises over Home.
                icon: KIcons.close,
                label: 'Close',
                color: k.onInk,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
            if (_hint)
              Positioned(
                left: 0,
                right: 0,
                bottom: padding.bottom + KSize.navZone,
                child: IgnorePointer(child: _SwipeHint(bounce: _bounce)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Where a short sits: from the very top of the screen down to a thin strip
/// at the foot, at the Shorts 9:16 shape, so it fills the height and the
/// sides that do not fit are trimmed, as Shorts are. The video and the stills
/// use the same frame, so a short does not jump when its video takes over.
class _ShortFrame extends StatelessWidget {
  const _ShortFrame({required this.child});

  final Widget child;

  /// The strip left under the short.
  static const double _footGap = KSpace.xs;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final ratio = KMediaAspect.short.ratio;
        var height = constraints.maxHeight - _footGap;
        var width = height * ratio;
        // A screen wider than the short at full height: fill the width.
        if (width < constraints.maxWidth) {
          width = constraints.maxWidth;
          height = width / ratio;
        }
        return ClipRect(
          child: OverflowBox(
            alignment: Alignment.topCenter,
            minWidth: width,
            maxWidth: width,
            minHeight: height,
            maxHeight: height,
            child: child,
          ),
        );
      },
    );
  }
}

/// One short: its still (until the video shows through) and its title over
/// a scrim at the foot.
class _ShortPage extends StatelessWidget {
  const _ShortPage({
    required this.moment,
    required this.showStill,
    required this.bottomInset,
  });

  final Moment moment;
  final bool showStill;
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Stack(
      key: Key('moments-viewer-${moment.videoId}'),
      fit: StackFit.expand,
      children: [
        if (showStill)
          ColoredBox(
            color: k.ink,
            child: _ShortFrame(
              child: KImageFill(
                image: CachedNetworkImageProvider(moment.thumbnailUrl),
              ),
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [k.scrim.withValues(alpha: 0), k.scrim],
              ),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                KSpace.gutter,
                KSpace.section,
                KSpace.gutter,
                bottomInset + KSpace.section,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Kharis Church',
                    style: KharisText.meta.copyWith(color: k.onInk),
                  ),
                  const SizedBox(height: KSpace.xxs),
                  Text(
                    moment.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: KharisText.itemTitle.copyWith(color: k.onInk),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// "Swipe up for more", with an arrow that nudges upwards.
class _SwipeHint extends StatelessWidget {
  const _SwipeHint({required this.bounce});

  final Animation<double> bounce;

  /// How far the arrow travels.
  static const double _travel = 10;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Column(
      key: const Key('moments-viewer-swipe-hint'),
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBuilder(
          animation: bounce,
          builder: (context, child) => Transform.translate(
            offset: Offset(0, -_travel * bounce.value),
            child: child,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(color: k.scrim, shape: BoxShape.circle),
            child: Padding(
              padding: const EdgeInsets.all(KSpace.md),
              child: KIcon(KIcons.chevronUp, size: KSize.icon, color: k.onInk),
            ),
          ),
        ),
        const SizedBox(height: KSpace.sm),
        Text(
          'Swipe up for more',
          style: KharisText.meta.copyWith(color: k.onInk),
        ),
      ],
    );
  }
}
