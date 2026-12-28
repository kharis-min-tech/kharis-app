import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'package:kharis_app/features/bible/presentation/widgets/listen_bar.dart';
import 'package:kharis_app/features/home/data/kharis_bible_api.dart';
import 'package:kharis_app/shared/providers/sound_focus_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

/// A Gospel chapter as film, full screen: its clips play one after another.
/// A tap on the picture pauses or plays, and the bar under it seeks.
class BibleFilmScreen extends ConsumerStatefulWidget {
  const BibleFilmScreen({super.key, required this.title, required this.films});

  /// The chapter and version, for example "John 3 · ESV".
  final String title;
  final List<BibleFilm> films;

  @override
  ConsumerState<BibleFilmScreen> createState() => _BibleFilmScreenState();
}

class _BibleFilmScreenState extends ConsumerState<BibleFilmScreen> {
  VideoPlayerController? _video;
  int _index = 0;
  bool _failed = false;
  bool _awake = false;

  late final SoundFocus _focus;

  @override
  void initState() {
    super.initState();
    _focus = ref.read(soundFocusProvider.notifier);
    unawaited(_open(0));
  }

  Future<void> _open(int index) async {
    final previous = _video?..removeListener(_onVideo);
    final video = VideoPlayerController.networkUrl(
      widget.films[index].playlist,
      formatHint: VideoFormat.hls,
    );
    setState(() {
      _index = index;
      _failed = false;
      _video = video;
    });
    unawaited(previous?.dispose());
    try {
      await video.initialize();
      if (!mounted || _video != video) return;
      video.addListener(_onVideo);
      _focus.claim(this);
      await video.play();
    } on Object {
      if (mounted && _video == video) setState(() => _failed = true);
    }
  }

  void _onVideo() {
    final value = _video?.value;
    if (value == null || !mounted) return;
    if (value.hasError && !_failed) setState(() => _failed = true);
    _keepAwake(value.isPlaying);
    if (value.isCompleted && _index < widget.films.length - 1) {
      unawaited(_open(_index + 1));
    }
  }

  void _keepAwake(bool on) {
    if (_awake == on) return;
    _awake = on;
    unawaited(WakelockPlus.toggle(enable: on));
  }

  void _toggle() {
    final video = _video;
    if (video == null || !video.value.isInitialized) return;
    if (video.value.isPlaying) {
      unawaited(video.pause());
    } else {
      _focus.claim(this);
      unawaited(video.play());
    }
  }

  @override
  void dispose() {
    _keepAwake(false);
    unawaited(_video?.dispose());
    final focus = _focus;
    unawaited(Future.microtask(() => focus.release(this)));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(soundFocusProvider, (_, owner) {
      if (owner != null && owner != this) unawaited(_video?.pause());
    });
    final k = context.k;
    final video = _video;
    final film = widget.films[_index];

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: k.ink,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  KIconButton(
                    key: const Key('bible-film-close'),
                    icon: KIcons.close,
                    label: 'Close film',
                    color: k.onInk,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Text(
                      '${widget.title} \u00b7 verses '
                      '${film.verseStart}\u2013${film.verseEnd}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KharisText.itemTitle.copyWith(color: k.onInk),
                    ),
                  ),
                ],
              ),
              Expanded(
                child: Center(
                  child: _failed
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'The film didn\u2019t play.',
                              style: KharisText.body.copyWith(color: k.onInk),
                            ),
                            const SizedBox(height: KSpace.x3),
                            KButton(
                              label: 'Try again',
                              onPressed: () => unawaited(_open(_index)),
                            ),
                          ],
                        )
                      : video == null
                      ? null
                      : ValueListenableBuilder(
                          valueListenable: video,
                          builder: (context, value, _) =>
                              _Picture(video, value, onTap: _toggle),
                        ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(KSpace.gutter),
                child: BibleMediaCredit(
                  copyright: film.copyright,
                  color: k.onInk,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The film, or a spinner until it is ready, with its seek bar.
class _Picture extends StatelessWidget {
  const _Picture(this.video, this.value, {required this.onTap});

  final VideoPlayerController video;
  final VideoPlayerValue value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    if (!value.isInitialized) {
      return KPlayButton(playing: false, loading: true, onPressed: onTap);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: AspectRatio(
            aspectRatio: value.aspectRatio,
            child: Semantics(
              button: true,
              label: value.isPlaying ? 'Pause film' : 'Play film',
              onTap: onTap,
              child: GestureDetector(
                key: const Key('bible-film-picture'),
                excludeFromSemantics: true,
                onTap: onTap,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    VideoPlayer(video),
                    if (!value.isPlaying || value.isBuffering)
                      IgnorePointer(
                        child: KPlayButton(
                          playing: false,
                          loading: value.isBuffering && value.isPlaying,
                          onPressed: onTap,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        VideoProgressIndicator(
          video,
          allowScrubbing: true,
          padding: const EdgeInsets.symmetric(vertical: KSpace.x3),
          colors: VideoProgressColors(
            playedColor: k.primary,
            bufferedColor: k.onInk.withValues(alpha: 0.4),
            backgroundColor: k.onInk.withValues(alpha: 0.2),
          ),
        ),
      ],
    );
  }
}
