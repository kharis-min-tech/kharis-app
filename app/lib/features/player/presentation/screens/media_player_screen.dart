import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import 'package:kharis_app/features/friends/providers/friends_providers.dart';
import 'package:kharis_app/features/notes/data/note_timeline_key.dart';
import 'package:kharis_app/features/notes/data/notepad.dart' show noteMoments;
import 'package:kharis_app/features/notes/presentation/widgets/sermon_notes_sheet.dart'
    show NoteTimelineBinding;
import 'package:kharis_app/features/player/data/audio_player_service.dart';
import 'package:kharis_app/features/player/data/playback_history.dart';
import 'package:kharis_app/features/player/data/time_skip.dart';
import 'package:kharis_app/features/player/presentation/media_mode.dart';
import 'package:kharis_app/features/player/presentation/playback_launcher.dart'
    show startAudioPlayback;
import 'package:kharis_app/features/player/presentation/widgets/download_button.dart';
import 'package:kharis_app/features/player/presentation/widgets/like_button.dart';
import 'package:kharis_app/features/player/presentation/widgets/media_mode_toggle.dart';
import 'package:kharis_app/features/player/presentation/widgets/playback_error_banner.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_actions.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_discovery.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_controls.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_grab_handle.dart';
import 'package:kharis_app/features/player/presentation/widgets/seek_bar.dart';
import 'package:kharis_app/features/player/presentation/widgets/youtube_web_embed.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/notes_provider.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/shared/providers/sound_focus_provider.dart';
import 'package:kharis_app/shared/widgets/artwork_image.dart';
import 'package:kharis_app/ui/components/components.dart';
import 'package:kharis_app/ui/components/k_layout.dart' show kClear;

export 'package:kharis_app/features/player/presentation/media_mode.dart';

/// Whether [a] and [b] are variants of the same physical message (API mp3,
/// `yt_` CMS doc, bare feed entry), which share one timeline.
bool _sameMessage(Sermon a, Sermon b) =>
    a.id == b.id ||
    NoteTimelineKey.of(a).canonical == NoteTimelineKey.of(b).canonical;

/// Unified media player: one screen for every message, whatever media it
/// carries. An Audio | Video segmented toggle switches engines in place,
/// handing the playback position across so the timeline never resets:
///
/// - Audio drives [AudioPlayerService] (just_audio) — mini-player, lock-screen
///   and CarPlay semantics are untouched.
/// - Video drives a [YoutubePlayerController]; while it owns playback the
///   audio source is fully stopped (not just paused) so the engines never
///   double-play or fight over the audio session.
/// - Switching back to audio disposes the YouTube controller outright — no
///   idle iframe keeps rendering behind an audio session — and the screen is
///   kept awake only while video is actually rolling.
///
/// Both engines save their position into one shared resume point
/// ([PlaybackHistory]), so a handoff is exact even when the other engine was
/// not the last one playing. That point lives on the AUDIO timeline: an API
/// sermon's video is the whole service and its mp3 starts [Sermon.videoStart]
/// into it, so every position crossing into or out of the video engine is
/// shifted by that offset. Previous / Next walk [queue] in both modes; in
/// audio mode the screen follows the audio engine as it moves through it.
class MediaPlayerScreen extends ConsumerStatefulWidget {
  const MediaPlayerScreen({
    super.key,
    required this.sermon,
    this.mode,
    this.queue,
    this.startAt,
  });

  final Sermon sermon;

  /// The medium to open. Null derives it from the sermon via
  /// [resolveInitialMode]; audio wins when both media exist.
  final MediaMode? mode;

  /// The list playback was launched from. Null uses the audio engine's
  /// current queue (opened from the mini player).
  final List<Sermon>? queue;

  /// Where to open, on the AUDIO timeline (a shared link's `t`). Wins over
  /// the live and saved positions; null keeps the usual resume behaviour.
  final Duration? startAt;

  /// A video that has not started after this long gets the error banner.
  static const Duration videoStartTimeout = Duration(seconds: 15);

  /// A video that played, then sits buffering this long, gets the banner.
  static const Duration videoStallTimeout = Duration(seconds: 20);

  /// Skips creating the real YouTube engine (and its wakelock) so widget tests
  /// can pump the video layout without platform views.
  @visibleForTesting
  static bool debugDisableVideoEngine = false;

  /// Stands in for the video engine's note binding while
  /// [debugDisableVideoEngine] is on, so tests can prove timestamp inserts
  /// and timestamp seeks route to the video engine. Its position stream also feeds
  /// the screen's video position persistence.
  @visibleForTesting
  static NoteTimelineBinding? debugVideoNoteBinding;

  /// Stands in for the YouTube controller's value stream while
  /// [debugDisableVideoEngine] is on, so tests can drive player states and
  /// errors (the error banner, the start watchdog).
  @visibleForTesting
  static Stream<YoutubePlayerValue>? debugVideoValues;

  /// The position the most recent video engine was started at.
  @visibleForTesting
  static Duration? debugLastVideoStart;

  /// The note pins most recently handed to the video seek bar (video
  /// timeline). The bar itself needs a live YouTube bridge, which
  /// [debugDisableVideoEngine] skips, so tests read the mapping here.
  @visibleForTesting
  static List<Duration>? debugLastVideoPins;

  @override
  ConsumerState<MediaPlayerScreen> createState() => _MediaPlayerScreenState();
}

/// Why the video engine is showing its error banner.
enum _VideoProblem { notEmbeddable, unavailable, failed, stalled, stopped }

class _MediaPlayerScreenState extends ConsumerState<MediaPlayerScreen> {
  late MediaMode _mode;

  /// The message on screen. Starts as [MediaPlayerScreen.sermon]; changes
  /// when the member skips, or the audio engine advances on its own.
  late Sermon _sermon;

  /// What Previous / Next walk while video owns playback (the audio engine,
  /// which holds the queue in audio mode, is stopped then).
  List<Sermon> _queueItems = const [];

  late final PlaybackHistory _history;
  late final AudioPlayerService _audio;

  YoutubePlayerController? _youtubeController;
  final List<StreamSubscription<Object?>> _videoSubs = [];
  Timer? _videoWatchdog;
  bool _wakelockOn = false;

  /// Whether the video is playing (or buffering towards it) right now, so
  /// leaving the app knows whether there is anything to hand to audio.
  bool _videoPlaying = false;

  /// Backgrounding: a playing video hands off to its audio recording (the
  /// WebView embed may not play in the background), or, with none, the
  /// member is told why it paused once they are back.
  late final AppLifecycleListener _lifecycle;
  bool _owesBackgroundNote = false;
  bool _switching = false;

  /// Last position the video engine reported (VIDEO timeline), kept so a
  /// dispose (when the bridge is already gone) still saves where the member
  /// was. Zero once the video ended, so nothing writes the finished point back.
  Duration _videoPosition = Duration.zero;
  DateTime? _lastVideoSave;
  bool _videoRecorded = false;

  /// Where the message begins inside the running video: [Sermon.videoStart]
  /// of its audio recording. Set when the engine starts; refreshed in build
  /// once the library reveals a video-only variant's audio twin.
  Duration _videoOffset = Duration.zero;

  /// Whether the video has played at all since the engine started, which
  /// decides the watchdog's limit and message.
  bool _videoPlayed = false;
  _VideoProblem? _videoProblem;

  /// Position handed to the web iframe embed, which takes it as a URL
  /// parameter rather than a controller call.
  int _webStartSeconds = 0;

  final ScrollController _scroll = ScrollController();

  /// The message video's identity in [soundFocusProvider] while it plays.
  final Object _videoSoundOwner = Object();
  late final SoundFocus _soundFocus;

  /// The audio transport and the scroll viewport, to tell when the
  /// transport has scrolled out of view ([_compact]).
  final _transportKey = GlobalKey();
  final _viewportKey = GlobalKey();

  /// The transport is out of view: the compact bar shows at the top.
  bool _compact = false;

  void _onPlayerScroll() {
    final transport =
        _transportKey.currentContext?.findRenderObject() as RenderBox?;
    final viewport =
        _viewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (transport == null || viewport == null || !transport.attached) return;
    final bottom = transport.localToGlobal(Offset(0, transport.size.height)).dy;
    final top = viewport.localToGlobal(Offset.zero).dy;
    final compact = bottom < top;
    if (compact != _compact) setState(() => _compact = compact);
  }

  /// Closes the player and opens Messages filtered by [apply] alone (any
  /// earlier filter is cleared; the list goes back to page 1).
  void _exploreMessages(void Function(WidgetRef ref) apply) {
    ref.read(selectedCategoryProvider.notifier).state = 'All';
    ref.read(selectedSeriesProvider.notifier).state = null;
    ref.read(selectedSpeakerProvider.notifier).state = null;
    ref.read(selectedArchiveYearProvider.notifier).state = null;
    apply(ref);
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.go('/messages');
  }

  /// "Explore" tiles for the message on screen: its series, its speaker,
  /// its topic; each opens Messages filtered to it.
  List<ExploreTile> _exploreTiles() {
    final series = _sermon.series?.trim() ?? '';
    final speaker = _sermon.speaker.trim();
    final topic = sermonTopic(_sermon);
    return [
      if (series.isNotEmpty)
        (
          id: 'series',
          label: 'More from $series',
          onTap: () => _exploreMessages(
            (ref) => ref.read(selectedSeriesProvider.notifier).state = series,
          ),
        ),
      if (speaker.isNotEmpty)
        (
          id: 'speaker',
          label: 'More from $speaker',
          onTap: () => _exploreMessages(
            (ref) => ref.read(selectedSpeakerProvider.notifier).state = speaker,
          ),
        ),
      if (topic.isNotEmpty && topic != 'All')
        (
          id: 'topic',
          label: topic,
          onTap: () => _exploreMessages(
            (ref) => ref.read(selectedCategoryProvider.notifier).state = topic,
          ),
        ),
    ];
  }

  /// Taps on the series or topic named under the title.
  final TapGestureRecognizer _extraRecognizer = TapGestureRecognizer();

  /// [_extraRecognizer] aimed at [label]'s messages; null when it names
  /// nothing to open.
  TapGestureRecognizer? _extraTap(String label) {
    final open = _openCollection(label);
    if (open == null) return null;
    return _extraRecognizer..onTap = open;
  }

  /// Opens the series or topic a player label names: Messages filtered to
  /// that series, else to the message's topic. Null when it names neither.
  VoidCallback? _openCollection(String label) {
    final series = _sermon.series?.trim() ?? '';
    if (series.isNotEmpty && label == series) {
      return () => _exploreMessages(
        (ref) => ref.read(selectedSeriesProvider.notifier).state = series,
      );
    }
    final topic = sermonTopic(_sermon);
    if (label.isEmpty || topic.isEmpty || topic == 'All') return null;
    return () => _exploreMessages(
      (ref) => ref.read(selectedCategoryProvider.notifier).state = topic,
    );
  }

  @override
  void initState() {
    super.initState();
    _history = ref.read(playbackHistoryProvider);
    _soundFocus = ref.read(soundFocusProvider.notifier);
    _audio = ref.read(audioPlayerServiceProvider);
    _sermon = widget.sermon;
    _scroll.addListener(_onPlayerScroll);
    // onHide, not onInactive: Control Center and the notification shade
    // only make the app inactive, and must not cut the video.
    _lifecycle = AppLifecycleListener(
      onHide: _onAppHidden,
      onShow: _onAppShown,
    );
    _mode = resolveInitialMode(widget.sermon, widget.mode);
    _queueItems = widget.queue ?? _audio.queue?.items ?? const <Sermon>[];
    if (_mode == MediaMode.video) {
      final startAt = widget.startAt;
      final handoff = startAt != null
          ? startAt + _offsetFor(_sermon)
          : _audioHandoff();
      // Video owns playback now: release the audio source and session
      // entirely so nothing competes in the background. The stop saves the
      // resume position, so the message picks up cleanly if audio returns.
      unawaited(_audio.stop());
      _startVideoEngine(startAt: handoff);
    } else if (widget.startAt != null) {
      // play() seeks in place when this message is already on air.
      unawaited(
        startAudioPlayback(
          ref,
          _sermon,
          startAt: widget.startAt,
          queue: _queueItems,
        ),
      );
    } else {
      _attachOrStartAudio();
    }
  }

  @override
  void dispose() {
    // Audio deliberately keeps playing on close — the mini player takes over.
    if (_mode == MediaMode.video) _saveVideoPosition();
    _disposeVideoEngine();
    final focus = _soundFocus;
    final owner = _videoSoundOwner;
    scheduleMicrotask(() => focus.release(owner));
    _scroll.dispose();
    _lifecycle.dispose();
    _extraRecognizer.dispose();
    super.dispose();
  }

  // ── Engine management ──────────────────────────────────────────────────────

  /// Where [sermon]'s message begins inside its video. The audio recording
  /// carries the offset (the yt_ CMS variant does not), so the twin wins.
  Duration _offsetFor(Sermon sermon) =>
      (_audioTwinOf(sermon) ?? sermon).videoStart ?? Duration.zero;

  /// The saved shared resume point (audio timeline) for [sermon]. Read
  /// through the audio recording so the end guard compares against the
  /// audio length, not a whole-service video's.
  Duration _savedAudioPoint(Sermon sermon) =>
      _history.resumePoint(_audioTwinOf(sermon) ?? sermon) ?? Duration.zero;

  /// A video-timeline position mapped onto the audio timeline.
  Duration _toAudio(Duration video) {
    final audio = video - _videoOffset;
    return audio.isNegative ? Duration.zero : audio;
  }

  /// An audio-timeline position mapped onto the running video's timeline.
  Duration _toVideo(Duration audio) => audio + _videoOffset;

  /// Every moment marked in this message's notes as seek-bar pins — each
  /// `[m:ss]` stamp in its notepad, and the position of any older
  /// one-note-per-moment note — on the timeline of the engine on screen.
  /// Notes live on the AUDIO timeline (one per message), so video mode shifts
  /// them by the same offset the handoff and the notes binding use. Watching
  /// the notes keeps the pins live as the notepad saves.
  /// Friends' notes on this message, on the timeline of the engine on
  /// screen (shifted for video like [_notePins]).
  List<SeekBarFriendNote> _friendNotes() {
    final isVideo = _mode == MediaMode.video;
    return [
      for (final (friend, note) in ref.watch(
        friendMessageNotesProvider(NoteTimelineKey.of(_sermon).canonical),
      ))
        SeekBarFriendNote(
          at: isVideo ? _toVideo(note.at) : note.at,
          name: friend.firstName,
          text: note.text,
        ),
    ];
  }

  List<Duration> _notePins() {
    final notes = ref.watch(sermonNotesProvider(NoteTimelineKey.of(_sermon)));
    final isVideo = _mode == MediaMode.video;
    return [
      for (final note in notes)
        for (final moment in noteMoments(note))
          isVideo ? _toVideo(moment) : moment,
    ];
  }

  /// Where video should start (video timeline): the live audio position when
  /// audio is on this message, else the shared saved resume point — shifted
  /// to where the message sits in the video. A fresh start therefore opens
  /// at the message itself in a full-service video.
  Duration _audioHandoff() {
    final offset = _offsetFor(_sermon);
    final playing = _audio.currentSermon;
    if (playing != null && _sameMessage(playing, _sermon)) {
      final live = _audio.position;
      if (live > Duration.zero) return live + offset;
    }
    return _savedAudioPoint(_sermon) + offset;
  }

  /// Starts audio, unless the service already holds this message healthy —
  /// opened from the mini player, or pushed right after [startPlayback] kicked
  /// the load off — in which case the screen just attaches to it.
  void _attachOrStartAudio() {
    if (_audio.currentSermon?.id == _sermon.id && _audio.failure == null) {
      return;
    }
    unawaited(startAudioPlayback(ref, _sermon, queue: _queueItems));
  }

  void _startVideoEngine({required Duration startAt}) {
    MediaPlayerScreen.debugLastVideoStart = startAt;
    _videoOffset = _offsetFor(_sermon);
    _videoPosition = startAt;
    _videoRecorded = false;
    _videoPlayed = false;
    _videoWatchdog?.cancel();
    _videoProblem = null;
    _lastVideoSave = null;
    if (kIsWeb) {
      // Web renders a direct iframe embed (YoutubeWebEmbed) instead of
      // youtube_player_iframe, whose platform view fails silently in release
      // builds. The embed reports nothing back, so the play is recorded now.
      _webStartSeconds = startAt.inSeconds;
      _recordVideoPlay();
      return;
    }
    if (MediaPlayerScreen.debugDisableVideoEngine) {
      _recordVideoPlay();
      final positions = MediaPlayerScreen.debugVideoNoteBinding?.position;
      if (positions != null) {
        _videoSubs.add(positions.listen(_onVideoPosition));
      }
      final values = MediaPlayerScreen.debugVideoValues;
      if (values != null) {
        _videoSubs.add(values.listen(_onVideoValue));
        _armVideoWatchdog();
      }
      return;
    }
    final controller = YoutubePlayerController.fromVideoId(
      videoId: _sermon.videoId!,
      autoPlay: true,
      startSeconds: startAt > Duration.zero
          ? startAt.inSeconds.toDouble()
          : null,
      params: const YoutubePlayerParams(
        showControls: true,
        showFullscreenButton: true,
        // Inline, not the OS fullscreen player: the shared transport row and
        // the Audio|Video toggle must stay reachable while video plays.
        playsInline: true,
      ),
    );
    _youtubeController = controller;
    _videoSubs
      ..add(controller.stream.listen(_onVideoValue))
      ..add(
        controller.videoStateStream.listen(
          (state) => _onVideoPosition(state.position),
        ),
      );
    _armVideoWatchdog();
  }

  /// An embed that never gets going (blocked network, a region lock without
  /// an error code) or one YouTube never delivers (it sits buffering), and a
  /// playing video that falls back to buffering for good, would otherwise
  /// spin forever with no way on. Armed at start and on every buffering;
  /// only real playback, a pause or the end stands it down.
  void _armVideoWatchdog() {
    if (_videoWatchdog?.isActive ?? false) return;
    final played = _videoPlayed;
    _videoWatchdog = Timer(
      played
          ? MediaPlayerScreen.videoStallTimeout
          : MediaPlayerScreen.videoStartTimeout,
      () {
        if (!mounted || _videoProblem != null) return;
        setState(
          () => _videoProblem = played
              ? _VideoProblem.stopped
              : _VideoProblem.stalled,
        );
      },
    );
  }

  void _disposeVideoEngine() {
    _videoWatchdog?.cancel();
    _videoWatchdog = null;
    _videoPlaying = false;
    for (final sub in _videoSubs) {
      unawaited(sub.cancel());
    }
    _videoSubs.clear();
    final controller = _youtubeController;
    _youtubeController = null;
    if (controller != null) unawaited(controller.close());
    if (_wakelockOn) {
      _wakelockOn = false;
      unawaited(WakelockPlus.disable());
    }
  }

  void _recordVideoPlay() {
    if (_videoRecorded) return;
    _videoRecorded = true;
    // The audio recording when there is one: its snapshot carries the audio
    // length and videoStart the shared (audio-timeline) point is measured on.
    _history.recordPlay(_audioTwin() ?? _sermon);
  }

  /// Throttled (5 s) save of the video position into the shared resume point.
  void _onVideoPosition(Duration position) {
    _videoPosition = position;
    final now = DateTime.now();
    final last = _lastVideoSave;
    if (last == null || now.difference(last) >= const Duration(seconds: 5)) {
      _lastVideoSave = now;
      _history.savePosition(_sermon, _toAudio(position));
    }
  }

  void _saveVideoPosition() {
    _history.savePosition(_sermon, _toAudio(_videoPosition));
    _lastVideoSave = DateTime.now();
  }

  void _onVideoValue(YoutubePlayerValue value) {
    _syncWakelock(value);
    _videoPlaying =
        !value.hasError &&
        (value.playerState == PlayerState.playing ||
            value.playerState == PlayerState.buffering);
    // The video holds the app's one sound while it plays.
    if (value.playerState == PlayerState.playing) {
      _soundFocus.claim(_videoSoundOwner);
    } else if (value.playerState == PlayerState.paused ||
        value.playerState == PlayerState.ended) {
      _soundFocus.release(_videoSoundOwner);
    }
    if (value.hasError) {
      _videoWatchdog?.cancel();
      final problem = switch (value.error) {
        YoutubeError.notEmbeddable ||
        YoutubeError.sameAsNotEmbeddable ||
        YoutubeError.sameAsNotEmbeddable2 => _VideoProblem.notEmbeddable,
        YoutubeError.videoNotFound ||
        YoutubeError.cannotFindVideo => _VideoProblem.unavailable,
        _ => _VideoProblem.failed,
      };
      if (mounted && _videoProblem != problem) {
        setState(() => _videoProblem = problem);
      }
      return;
    }
    switch (value.playerState) {
      case PlayerState.playing:
        _videoPlayed = true;
        _videoWatchdog?.cancel();
        if (!_videoRecorded) {
          _recordVideoPlay();
          final speed = _audio.speed;
          if (speed != 1.0) {
            unawaited(_youtubeController?.setPlaybackRate(speed));
          }
        }
        if (_videoProblem != null && mounted) {
          setState(() => _videoProblem = null);
        }
      case PlayerState.paused:
        _videoWatchdog?.cancel();
        _saveVideoPosition();
      case PlayerState.ended:
        // Forget the last tick too: later saves (dispose, switch, skip) must
        // not write the finished point back over the cleared one.
        _videoPosition = Duration.zero;
        _history.markFinished(_sermon);
        if (_audio.repeatOne) {
          final controller = _youtubeController;
          if (controller != null) {
            unawaited(controller.seekTo(seconds: 0, allowSeekAhead: true));
            unawaited(controller.playVideo());
          }
        }
      case PlayerState.buffering:
        _armVideoWatchdog();
      case PlayerState.cued:
        _videoWatchdog?.cancel();
      case PlayerState.unStarted:
      case PlayerState.unknown:
        break;
    }
  }

  void _syncWakelock(YoutubePlayerValue value) {
    // The test seam has no wakelock plugin behind it.
    if (MediaPlayerScreen.debugDisableVideoEngine) return;
    final active =
        value.playerState == PlayerState.playing ||
        value.playerState == PlayerState.buffering;
    if (active == _wakelockOn) return;
    _wakelockOn = active;
    unawaited(WakelockPlus.toggle(enable: active));
  }

  /// The video engine's position for a handoff, on the AUDIO timeline: a
  /// live query when the bridge is up, else the last reported tick, else the
  /// shared saved point.
  Future<Duration> _videoHandoff() async {
    final controller = _youtubeController;
    if (controller != null) {
      try {
        final seconds = await controller.currentTime;
        final live = Duration(milliseconds: (seconds * 1000).round());
        if (live > Duration.zero) return _toAudio(live);
      } catch (_) {
        // Bridge gone (already closed / never loaded): fall through.
      }
    }
    if (_videoPosition > Duration.zero) return _toAudio(_videoPosition);
    return _savedAudioPoint(_sermon);
  }

  /// Switches engines in place, handing the playback position across
  /// (mapped through [Sermon.videoStart], see [MediaPlayerScreen]).
  Future<void> _switchMode(MediaMode target) async {
    if (target == _mode || _switching) return;
    if (target == MediaMode.video) {
      if (!_sermon.hasVideo) return;
      final handoff = _audioHandoff();
      // Full stop, not pause: the video session must not fight a live
      // audio source. The stop also saves the shared resume point.
      unawaited(_audio.stop());
      _startVideoEngine(startAt: handoff);
      setState(() => _mode = MediaMode.video);
      return;
    }

    final twin = _audioTwin();
    if (twin == null) return;
    // Held only across the position query: the audio load below can take up
    // to its timeout, and a Video tap meanwhile must still switch back.
    _switching = true;
    final Duration handoff;
    try {
      handoff = await _videoHandoff();
    } finally {
      _switching = false;
    }
    if (!mounted || _mode != MediaMode.video) return;
    _handOffToAudio(twin, handoff);
  }

  /// Video -> audio at [handoff] (audio timeline): saves the shared point,
  /// releases the video engine and starts [twin] there.
  void _handOffToAudio(Sermon twin, Duration handoff) {
    _history.savePosition(_sermon, handoff);
    _lastVideoSave = DateTime.now();
    // Dispose, don't pause: an iframe kept alive under an audio session is
    // exactly the battery drain this screen exists to avoid.
    _disposeVideoEngine();
    _adoptIntoQueue(twin);
    setState(() {
      _sermon = twin;
      _mode = MediaMode.audio;
    });
    // The engine seeks at load time, so the member hears the handoff
    // point straight away instead of a blip from the old resume point.
    unawaited(
      startAudioPlayback(
        ref,
        twin,
        startAt: handoff > Duration.zero ? handoff : null,
        queue: _queueItems,
      ),
    );
  }

  /// The app left the screen (home, app switcher, lock): a playing video
  /// carries on as its audio recording from the same point, so the message
  /// keeps going on the lock screen / notification. Uses the last reported
  /// tick, not a live bridge query: the WebView may already be suspending.
  void _onAppHidden() {
    if (_mode != MediaMode.video || !_videoPlaying || _switching) return;
    final twin = _audioTwin();
    if (twin == null) {
      _owesBackgroundNote = true;
      return;
    }
    _handOffToAudio(twin, _toAudio(_videoPosition));
  }

  void _onAppShown() {
    if (!_owesBackgroundNote || !mounted) return;
    _owesBackgroundNote = false;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text(
          'Video pauses in the background; this message has no audio '
          'version.',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// The audio recording of the message on screen. See [_audioTwinOf].
  Sermon? _audioTwin() => _audioTwinOf(_sermon);

  /// The audio recording of [sermon]: itself when it carries one, else the
  /// library's mp3 of the same video.
  Sermon? _audioTwinOf(Sermon sermon) {
    if (sermon.hasAudio) return sermon;
    final videoId = sermon.videoId;
    if (videoId == null || videoId.isEmpty) return null;
    final library = ref.read(sermonsProvider).valueOrNull ?? const <Sermon>[];
    for (final candidate in library) {
      if (candidate.hasAudio && candidate.videoId == videoId) return candidate;
    }
    return null;
  }

  /// Puts [sermon] in place of any other variant of its message in
  /// [_queueItems], so a queue built around it (audio after a twin swap,
  /// video after the engine moved) finds it where the member launched it,
  /// instead of collapsing to a one-item queue.
  void _adoptIntoQueue(Sermon sermon) {
    if (_queueItems.any((s) => s.id == sermon.id)) return;
    _queueItems = [
      for (final s in _queueItems) _sameMessage(s, sermon) ? sermon : s,
    ];
  }

  // ── Queue (video mode) ─────────────────────────────────────────────────────

  /// The video-mode queue: any entry with a medium to play.
  PlaybackQueue get _videoQueue =>
      PlaybackQueue.from(_sermon, _queueItems, (s) => s.hasAudio || s.hasVideo);

  /// Opens [target] in place: video when it has one, else hands it to audio.
  void _openInVideoMode(Sermon target) {
    _saveVideoPosition();
    _disposeVideoEngine();
    if (target.hasVideo) {
      setState(() => _sermon = target);
      _startVideoEngine(startAt: _savedAudioPoint(target) + _offsetFor(target));
      return;
    }
    setState(() {
      _sermon = target;
      _mode = MediaMode.audio;
    });
    unawaited(startAudioPlayback(ref, target, queue: _queueItems));
  }

  void _restartVideo() {
    final controller = _youtubeController;
    if (controller == null) return;
    unawaited(controller.seekTo(seconds: 0, allowSeekAhead: true));
  }

  /// Follows the audio engine through its queue (Next, lock-screen skip,
  /// auto-advance), so the title, artwork and notes always match what plays.
  ///
  /// The launch list is kept while it holds the message on air: the audio
  /// queue is filtered to audio-bearing entries, and adopting it would drop
  /// the video-only ones from Previous / Next once the member is back in
  /// video. Only playback that moved outside the list replaces it.
  void _followAudioQueue(PlaybackQueue? queue) {
    if (queue == null || _mode != MediaMode.audio || !mounted) return;
    final current = queue.current;
    if (_queueItems.any((s) => _sameMessage(s, current))) {
      _adoptIntoQueue(current);
    } else {
      _queueItems = queue.items;
    }
    if (current.id != _sermon.id) {
      setState(() => _sermon = current);
    }
  }

  /// How the notes sheet binds to the video engine, or null in audio mode —
  /// the sheet's own audio-service default is already the audio engine.
  ///
  /// Video mode must pass a binding: the audio source is fully stopped here,
  /// so without one Insert would have no position and a timestamp tap would
  /// wake audio playback underneath the video.
  ///
  /// Notes share the audio timeline (one notepad per message), so the
  /// binding stamps `video - videoStart` and seeks to `stamp + videoStart`.
  NoteTimelineBinding? _videoNoteBinding() {
    if (_mode != MediaMode.video) return null;
    final NoteTimelineBinding? engine;
    if (MediaPlayerScreen.debugDisableVideoEngine) {
      engine = MediaPlayerScreen.debugVideoNoteBinding;
    } else if (kIsWeb) {
      // The iframe embed has no JS bridge: no live position (Insert is
      // unavailable), and a seek recreates the embed at the stamp via
      // the keyed start parameter.
      engine = NoteTimelineBinding(
        seek: (target) async {
          if (!mounted) return;
          setState(() => _webStartSeconds = target.inSeconds);
        },
      );
    } else {
      final controller = _youtubeController;
      engine = controller == null
          ? null
          : NoteTimelineBinding(
              position: _videoNotePositions(controller),
              seek: (target) => controller.seekTo(
                seconds: target.inMilliseconds / 1000,
                allowSeekAhead: true,
              ),
            );
    }
    if (engine == null || _videoOffset == Duration.zero) return engine;
    final seek = engine.seek;
    return NoteTimelineBinding(
      position: engine.position?.map(_toAudio),
      seek: seek == null ? null : (target) => seek(_toVideo(target)),
    );
  }

  /// The note sheet's position source for the video engine.
  ///
  /// [YoutubePlayerController.videoStateStream] only ticks while the video is
  /// PLAYING — the iframe clears its update interval on every other state —
  /// and, as a broadcast stream, never replays to a new subscriber. A sheet
  /// opened over a PAUSED video (the natural note-taking moment) would
  /// therefore never see a position and Insert would stay unavailable.
  /// Seed the stream with a one-shot `currentTime` query so the paused case
  /// is covered, then follow the live ticks.
  Stream<Duration> _videoNotePositions(
    YoutubePlayerController controller,
  ) async* {
    try {
      final seconds = await controller.currentTime;
      yield Duration(milliseconds: (seconds * 1000).round());
    } catch (_) {
      // Bridge gone / not ready: fall through to the live stream; Insert
      // waits for the first tick.
    }
    yield* controller.videoStateStream.map((state) => state.position);
  }

  /// The active engine's position for a share link, on the AUDIO timeline
  /// so one link means the same moment in audio and in video.
  Duration _sharePosition() {
    if (_mode == MediaMode.video) return _toAudio(_videoPosition);
    final playing = _audio.currentSermon;
    return playing != null && _sameMessage(playing, _sermon)
        ? _audio.position
        : Duration.zero;
  }

  /// Starts the video again, in the app, from where it stopped.
  void _retryVideo() {
    final at = _videoPosition;
    setState(() {
      _disposeVideoEngine();
      _startVideoEngine(startAt: at);
    });
  }

  // ── Up next / More like this ───────────────────────────────────────────────

  /// The message Next moves to: the video queue's in video mode, else the
  /// audio engine's while it plays the message on screen. Null at the end
  /// of the queue (the card hides; Next is disabled there too).
  Sermon? _upNext() {
    if (_mode == MediaMode.video) return _videoQueue.next;
    final queue = ref.watch(playbackQueueProvider).valueOrNull;
    if (queue == null || !_sameMessage(queue.current, _sermon)) return null;
    return queue.next;
  }

  /// Same as the Next control: the audio engine skips (the screen follows
  /// it), or video opens the next entry in place.
  void _playUpNext(Sermon next) {
    _scrollToTop();
    if (_mode == MediaMode.video) {
      _openInVideoMode(next);
      return;
    }
    unawaited(_audio.skipToNext());
  }

  /// Plays [target] from the "More like this" [rail] in place. The rail
  /// becomes the queue, so Next and Up next carry on through it.
  void _openRelated(Sermon target, List<Sermon> rail) {
    _scrollToTop();
    _queueItems = rail;
    if (_mode == MediaMode.video) {
      _openInVideoMode(target);
      return;
    }
    if (target.hasAudio) {
      setState(() => _sermon = target);
      unawaited(startAudioPlayback(ref, target, queue: rail));
      return;
    }
    // A video-only message: video takes over in place, as in the toggle.
    unawaited(_audio.stop());
    setState(() {
      _sermon = target;
      _mode = MediaMode.video;
    });
    _startVideoEngine(startAt: _savedAudioPoint(target) + _offsetFor(target));
  }

  /// Brings the new message's artwork and controls back into view.
  void _scrollToTop() {
    if (!_scroll.hasClients || _scroll.offset == 0) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(0);
    } else {
      unawaited(
        _scroll.animateTo(
          0,
          duration: KMotion.fast,
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  // ── Layout ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<PlaybackQueue?>>(
      playbackQueueProvider,
      (_, next) => _followAudioQueue(next.valueOrNull),
    );
    // Something else took the sound (a clip, the Home video unmuted, audio
    // resumed from the lock screen): the message video pauses.
    ref.listen(soundFocusProvider, (_, owner) {
      if (owner != null &&
          owner != _videoSoundOwner &&
          _mode == MediaMode.video) {
        unawaited(_youtubeController?.pauseVideo());
      }
    });
    final isVideo = _mode == MediaMode.video;
    if (isVideo && !_sermon.hasAudio) {
      // A video-only variant finds its audio twin, and the videoStart it
      // carries, in the library: follow the library as it arrives so the
      // Audio option appears and positions map through the right offset.
      ref.watch(sermonsProvider);
      _videoOffset = _offsetFor(_sermon);
    }
    final k = context.k;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final upNext = _upNext();
    final related = ref.watch(relatedMessagesProvider(_sermon));
    final explore = _exploreTiles();

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: kClear(k.bg),
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: k.bg,
        body: Column(
          children: [
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  // No back button: the handle shows the player closes with
                  // a swipe down, like a sheet.
                  PlayerGrabHandle(onClose: () => Navigator.of(context).pop()),
                  // The video stays pinned outside the scrollable so a
                  // swipe on the picture never scrolls the page out from
                  // under playback (tester feedback); everything below
                  // it still scrolls.
                  if (isVideo)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        KSpace.gutter,
                        KSpace.md,
                        KSpace.gutter,
                        0,
                      ),
                      child: _buildVideoSurface(context),
                    ),
                ],
              ),
            ),
            Expanded(
              child: SafeArea(
                top: false,
                // Clamping: the page only scrolls when it truly overflows
                // and never rubber-bands the artwork (tester feedback).
                child: Stack(
                  key: _viewportKey,
                  children: [
                    LayoutBuilder(
                      builder: (context, viewport) => NotificationListener<ScrollNotification>(
                        onNotification: _onPageScroll,
                        child: SingleChildScrollView(
                          key: const Key('player-scroll'),
                          controller: _scroll,
                          physics: const ClampingScrollPhysics(),
                          padding: const EdgeInsets.only(
                            bottom: KSpace.section,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // The player stands alone on the first screen; the
                              // suggestions start below it, never beside playback.
                              ConstrainedBox(
                                key: const Key('player-main'),
                                constraints: BoxConstraints(
                                  minHeight: viewport.maxHeight,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        KSpace.gutter,
                                        KSpace.md,
                                        KSpace.gutter,
                                        KSpace.x3,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          if (!isVideo) ...[
                                            _buildArtwork(),
                                            const SizedBox(
                                              height: KSpace.gutter,
                                            ),
                                          ],
                                          _buildInfo(context),
                                          const SizedBox(height: KSpace.x3),
                                          MediaModeToggle(
                                            sermon: isVideo
                                                ? _sermon.copyWith(
                                                    audioUrl:
                                                        _audioTwin()?.audioUrl,
                                                  )
                                                : _sermon,
                                            activeMode: _mode,
                                            onSelect: (mode) =>
                                                unawaited(_switchMode(mode)),
                                          ),
                                          const SizedBox(height: KSpace.x3),
                                          if (isVideo)
                                            _buildVideoTransport()
                                          else
                                            KeyedSubtree(
                                              key: _transportKey,
                                              child: _buildAudioTransport(),
                                            ),
                                        ],
                                      ),
                                    ),
                                    // Full width: the chips scroll to the
                                    // screen's edge.
                                    PlayerActions(
                                      sermon: _sermon,
                                      timeline: _videoNoteBinding(),
                                      asVideo: isVideo,
                                      positionOf: _sharePosition,
                                    ),
                                    const SizedBox(height: KSpace.x3),
                                  ],
                                ),
                              ),
                              // Below the player, Spotify-style panels: about the
                              // message, more like it, where to explore, up next.
                              if ((_sermon.description?.trim() ?? '')
                                  .isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: KSpace.md,
                                  ),
                                  child: PlayerDiscoveryPanel(
                                    child: AboutMessageCard(
                                      sermon: _sermon,
                                      onSeries:
                                          (_sermon.series?.trim() ?? '').isEmpty
                                          ? null
                                          : () => _exploreMessages(
                                              (ref) =>
                                                  ref
                                                      .read(
                                                        selectedSeriesProvider
                                                            .notifier,
                                                      )
                                                      .state = _sermon.series!
                                                      .trim(),
                                            ),
                                    ),
                                  ),
                                ),
                              if (related.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: KSpace.xl,
                                  ),
                                  child: PlayerDiscoveryPanel(
                                    child: RelatedMessagesRail(
                                      sermons: related,
                                      onOpen: (target) =>
                                          _openRelated(target, related),
                                      onSeeAll: () => _exploreMessages((_) {}),
                                    ),
                                  ),
                                ),
                              if (explore.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: KSpace.xl,
                                  ),
                                  child: PlayerDiscoveryPanel(
                                    child: ExploreMessagesRow(tiles: explore),
                                  ),
                                ),
                              if (upNext != null)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: KSpace.xl,
                                  ),
                                  child: PlayerDiscoveryPanel(
                                    child: UpNextCard(
                                      sermon: upNext,
                                      onTap: () => _playUpNext(upNext),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    // Audio: once the transport scrolls away, a compact bar
                    // keeps the message and play/pause at the top (video keeps
                    // its picture pinned above, so it needs none).
                    if (!isVideo)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          ignoring: !_compact,
                          child: AnimatedOpacity(
                            opacity: _compact ? 1 : 0,
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : KMotion.fast,
                            child: _CompactPlayerBar(
                              sermon: _sermon,
                              onTap: _scrollToTop,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVideoSurface(BuildContext context) {
    final Widget player;
    if (kIsWeb) {
      // Keyed on the start position: a timestamp seek bumps
      // _webStartSeconds, and the fresh key rebuilds the iframe at that
      // moment — the embed has no JS bridge to seek in place.
      player = YoutubeWebEmbed(
        key: ValueKey('yt-web-${_sermon.videoId}-$_webStartSeconds'),
        videoId: _sermon.videoId!,
        startSeconds: _webStartSeconds,
      );
    } else if (_youtubeController != null) {
      player = YoutubePlayer(
        key: ValueKey('yt-${_sermon.videoId}'),
        controller: _youtubeController!,
      );
    } else {
      // debugDisableVideoEngine: chrome renders, no engine runs.
      player = ColoredBox(color: context.k.ink);
    }
    // The embed is a NATIVE platform view (WebView). Android composites those
    // outside the Flutter layer, so neither ClipRRect nor
    // Clip.antiAliasWithSaveLayer rounds it - verified on device, the corners
    // stayed hard, which is what made the video read as "slapped on" beside
    // the rounded artwork (tester feedback).
    // So the rounding is painted ON TOP instead: four corner slivers in the
    // page colour behind the video, over the video.
    // Flat, like _buildArtwork: no glow under the frame.
    final pageColor = context.k.bg;
    return Stack(
      children: [
        AspectRatio(aspectRatio: 16 / 9, child: player),
        // Never steal taps from the player controls underneath.
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: KCornerMask(radius: KRadius.card, color: pageColor),
            ),
          ),
        ),
      ],
    );
  }

  /// Audio transport: the existing just_audio streams — no extra polling.
  Widget _buildAudioTransport() {
    final position = ref.watch(positionProvider).valueOrNull ?? Duration.zero;
    final duration = ref.watch(durationProvider).valueOrNull ?? Duration.zero;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlaybackErrorBanner(sermonId: _sermon.id),
        SeekBar(
          position: position,
          duration: duration,
          onSeek: _audio.seek,
          pins: _notePins(),
          friendNotes: _friendNotes(),
          seed: _sermon.id.hashCode,
        ),
        const SizedBox(height: KSpace.x3),
        const PlayerControls(),
      ],
    );
  }

  Widget _buildVideoTransport() {
    final problem = _videoProblem;
    final banner = problem == null
        ? null
        : _VideoErrorBanner(
            problem: problem,
            onListen: _audioTwin() == null
                ? null
                : () => unawaited(_switchMode(MediaMode.audio)),
            onRetry: _retryVideo,
          );
    final pins = _notePins();
    final friendNotes = _friendNotes();
    MediaPlayerScreen.debugLastVideoPins = pins;
    final controller = _youtubeController;
    if (controller == null) {
      // Web iframe (and the test seam) have no JS bridge; the embed's native
      // YouTube controls are the transport there.
      return banner ?? const SizedBox.shrink();
    }
    final queue = _videoQueue;
    final repeatOn = ref.watch(repeatOneProvider).valueOrNull ?? false;
    final speed = ref.watch(playbackSpeedProvider).valueOrNull ?? 1.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?banner,
        _VideoTransport(
          controller: controller,
          queue: queue,
          speed: speed,
          repeatOn: repeatOn,
          pins: pins,
          friendNotes: friendNotes,
          onSetSpeed: (value) {
            unawaited(controller.setPlaybackRate(value));
            // One persisted rate for both engines.
            unawaited(_audio.setSpeed(value));
          },
          onToggleRepeat: () => unawaited(_audio.setRepeatOne(!repeatOn)),
          onRestart: _restartVideo,
          onOpen: _openInVideoMode,
        ),
      ],
    );
  }

  /// The series or topic as an overline (a tap opens its messages), the
  /// title with the save actions beside it, then who preached it.
  Widget _buildInfo(BuildContext context) {
    final k = context.k;
    final label = (_sermon.series ?? _sermon.category ?? '').trim();
    final overline = (label.isEmpty ? 'Now playing' : label).toUpperCase();
    final open = _openCollection(label);
    final speaker = _sermon.speaker.trim();
    // The overline already names the series, so the topic trails the speaker.
    final extra = (_sermon.category ?? _sermon.series ?? '').trim();
    final hasExtra = extra.isNotEmpty && extra != speaker;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: open != null,
          label: open == null ? null : 'Open $label',
          excludeSemantics: open != null,
          child: GestureDetector(
            key: const Key('player-header-collection'),
            onTap: open,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: KSpace.xs),
              child: Text(
                overline,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: KharisText.overline.copyWith(color: k.muted),
              ),
            ),
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                _sermon.title,
                style: KharisText.headline.copyWith(color: k.text),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: KSpace.md),
            DownloadButton(sermon: _audioTwin() ?? _sermon),
            LikeButton(sermon: _sermon),
          ],
        ),
        if (speaker.isNotEmpty || hasExtra)
          // One line: the speaker, then the series or topic.
          Text.rich(
            TextSpan(
              children: [
                if (speaker.isNotEmpty) TextSpan(text: speaker),
                if (speaker.isNotEmpty && hasExtra) const TextSpan(text: ' · '),
                if (hasExtra)
                  TextSpan(text: extra, recognizer: _extraTap(extra)),
              ],
            ),
            style: KharisText.meta.copyWith(color: k.muted),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    );
  }

  /// Square, as wide as the page allows, but never so tall that it pushes
  /// the transport off a short or wide screen.
  Widget _buildArtwork() {
    final side = MediaQuery.sizeOf(context).height * _artworkMaxHeightFraction;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: side),
        child: AspectRatio(
          aspectRatio: 1,
          child: ArtworkImage(
            url: _sermon.artworkUrl,
            gradientIndex: _sermon.artworkColor ?? 0,
            radius: KRadius.card,
          ),
        ),
      ),
    );
  }

  /// The most of the screen's height the artwork may take.
  static const double _artworkMaxHeightFraction = 0.45;

  /// How far the page is pulled down past its top in the drag under way.
  double _pullDown = 0;

  /// Closes the player when the page is pulled down from its top and let go,
  /// the swipe the grab handle advertises.
  bool _onPageScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    switch (notification) {
      case OverscrollNotification(:final overscroll, :final dragDetails)
          when dragDetails != null && overscroll < 0:
        _pullDown -= overscroll;
      case ScrollUpdateNotification(:final dragDetails)
          when dragDetails != null:
        _pullDown = 0;
      case ScrollEndNotification():
        final close = _pullDown >= KSize.cta;
        _pullDown = 0;
        if (close) unawaited(Navigator.of(context).maybePop());
      default:
        break;
    }
    return false;
  }
}

// ── Video error ───────────────────────────────────────────────────────────────

/// Why the video will not play, with the two ways forward: hear the same
/// message instead, or watch it in the YouTube app.
class _VideoErrorBanner extends StatelessWidget {
  const _VideoErrorBanner({
    required this.problem,
    required this.onRetry,
    this.onListen,
  });

  final _VideoProblem problem;

  /// Tries the video again in the app (it never leaves for YouTube).
  final VoidCallback onRetry;
  final VoidCallback? onListen;

  String get _message => switch (problem) {
    _VideoProblem.notEmbeddable =>
      'This video can\u2019t be played inside the app.',
    _VideoProblem.unavailable => 'This video is no longer on YouTube.',
    _VideoProblem.failed => 'This video couldn\u2019t be played.',
    _VideoProblem.stalled => 'This video is taking too long to start.',
    _VideoProblem.stopped => 'This video stopped loading.',
  };

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.x3),
      child: KErrorBanner(
        message: _message,
        actions: [
          if (onListen != null)
            KBannerAction(label: 'Listen instead', onPressed: onListen),
          KBannerAction(label: 'Try again', onPressed: onRetry),
        ],
      ),
    );
  }
}

// ── Video transport ───────────────────────────────────────────────────────────

/// Seek bar + transport row bound to the YouTube engine.
///
/// Position comes from the controller's own [YoutubePlayerController
/// .videoStateStream] — the package's existing update channel, mirroring how
/// audio leans on just_audio's streams; no polling timer is added.
class _VideoTransport extends StatelessWidget {
  const _VideoTransport({
    required this.controller,
    required this.queue,
    required this.speed,
    required this.repeatOn,
    required this.pins,
    required this.friendNotes,
    required this.onSetSpeed,
    required this.onToggleRepeat,
    required this.onRestart,
    required this.onOpen,
  });

  final YoutubePlayerController controller;
  final PlaybackQueue queue;
  final double speed;
  final bool repeatOn;

  /// Note pins, already on the video timeline.
  final List<Duration> pins;

  /// Friends' notes, already on the video timeline.
  final List<SeekBarFriendNote> friendNotes;
  final ValueChanged<double> onSetSpeed;
  final VoidCallback onToggleRepeat;
  final VoidCallback onRestart;
  final ValueChanged<Sermon> onOpen;

  void _seek(Duration target) {
    unawaited(
      controller.seekTo(
        seconds: target.inMilliseconds / 1000,
        allowSeekAhead: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<YoutubePlayerValue>(
      stream: controller.stream,
      initialData: controller.value,
      builder: (context, valueSnapshot) {
        final value = valueSnapshot.data ?? controller.value;
        final state = value.playerState;
        final duration = value.metaData.duration;

        return StreamBuilder<YoutubeVideoState>(
          stream: controller.videoStateStream,
          builder: (context, stateSnapshot) {
            final position = stateSnapshot.data?.position ?? Duration.zero;
            final skips = queueSkips(
              queue: queue,
              position: position,
              onRestart: onRestart,
              onPrevious: () => onOpen(queue.previous!),
              onNext: () => onOpen(queue.next!),
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SeekBar(
                  position: position,
                  duration: duration,
                  onSeek: _seek,
                  pins: pins,
                  friendNotes: friendNotes,
                  seed:
                      queue.items.elementAtOrNull(queue.index)?.id.hashCode ??
                      0,
                ),
                const SizedBox(height: KSpace.x3),
                PlayerControls(
                  transport: TransportBinding(
                    isPlaying: state == PlayerState.playing,
                    // unStarted is NOT buffering: an embed that never starts
                    // is the watchdog's job, not an endless spinner.
                    isBuffering: state == PlayerState.buffering,
                    speed: speed,
                    repeatOn: repeatOn,
                    onPlay: controller.playVideo,
                    onPause: controller.pauseVideo,
                    onSetSpeed: onSetSpeed,
                    onToggleRepeat: onToggleRepeat,
                    onPrevious: skips.previous,
                    onNext: skips.next,
                    onSeekBy: (offset) =>
                        _seek(TimeSkip.target(position, offset, duration)),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

/// The player's top bar once the transport has scrolled away (audio): the
/// message and who preached it, play/pause, and a thin progress line.
/// Tapping it returns to the full player.
class _CompactPlayerBar extends ConsumerWidget {
  const _CompactPlayerBar({required this.sermon, required this.onTap});

  final Sermon sermon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = context.k;
    final service = ref.read(audioPlayerServiceProvider);
    final state = ref.watch(playerStateProvider).valueOrNull;
    // Idle counts as stopped: see PlayerControls.
    final playing =
        (state?.playing ?? false) &&
        state?.processingState != ProcessingState.completed &&
        state?.processingState != ProcessingState.idle;
    final position = ref.watch(positionProvider).valueOrNull ?? Duration.zero;
    final duration = ref.watch(durationProvider).valueOrNull ?? Duration.zero;
    final progress = duration.inMilliseconds <= 0
        ? 0.0
        : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
    return Material(
      key: const Key('player-compact-bar'),
      color: k.surface,
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                KSpace.gutter,
                KSpace.md,
                KSpace.md,
                KSpace.md,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          sermon.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: KharisText.itemTitle.copyWith(color: k.text),
                        ),
                        if (sermon.speaker.trim().isNotEmpty)
                          Text(
                            sermon.speaker,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: KharisText.meta.copyWith(color: k.muted),
                          ),
                      ],
                    ),
                  ),
                  KIconButton(
                    key: const Key('player-compact-play'),
                    icon: playing ? KIcons.pause : KIcons.play,
                    label: playing ? 'Pause' : 'Play',
                    onPressed: () =>
                        unawaited(playing ? service.pause() : service.resume()),
                  ),
                ],
              ),
            ),
            ColoredBox(
              color: k.surface2,
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: progress,
                  child: ColoredBox(
                    color: k.primary,
                    child: const SizedBox(height: KSize.tabUnderline),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
