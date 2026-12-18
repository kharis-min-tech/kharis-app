import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import 'package:kharis_app/features/notes/presentation/widgets/sermon_notes_sheet.dart'
    show NoteTimelineBinding;
import 'package:kharis_app/features/player/data/audio_player_service.dart';
import 'package:kharis_app/features/player/data/playback_history.dart';
import 'package:kharis_app/features/player/presentation/widgets/video_error_banner.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/sound_focus_provider.dart';

/// The player screen's video engine: one YouTube embed for the message on
/// screen, and everything that keeps it honest.
///
/// - Saves where the member is into the shared resume point (throttled, and
///   on pause), so audio picks up at the same moment.
/// - Records the play in history once the video actually plays.
/// - Keeps the screen awake only while the video is rolling.
/// - Holds the app's one sound while playing ([soundFocusProvider]).
/// - Notices a video that never starts or stops loading for good (the
///   watchdog), and YouTube's own errors, as a [problem] for the banner.
///
/// Positions come in two timelines. An API sermon's video is the whole
/// service and its mp3 starts [Sermon.videoStart] into it, so the video
/// timeline runs [offset] ahead of the audio one. Saved points, note stamps
/// and share links all live on the AUDIO timeline; [toAudio] and [toVideo]
/// convert.
///
/// Listeners hear when [controller], [problem] or [webStartSeconds] change.
class MessageVideoEngine extends ChangeNotifier {
  MessageVideoEngine({
    required this._history,
    required this._audio,
    required this._soundFocus,
    required this._audioTwinOf,
  });

  final PlaybackHistory _history;

  /// Read for the shared speed and repeat settings.
  final AudioPlayerService _audio;
  final SoundFocus _soundFocus;

  /// The audio recording of a message: itself, or the library's mp3 of the
  /// same video. It carries [Sermon.videoStart] and the audio length.
  final Sermon? Function(Sermon sermon) _audioTwinOf;

  /// A video that has not started after this long gets the error banner.
  static const Duration startTimeout = Duration(seconds: 15);

  /// A video that played, then sits buffering this long, gets the banner.
  static const Duration stallTimeout = Duration(seconds: 20);

  /// Test hooks, set through the `MediaPlayerScreen.debug…` forwarders.
  ///
  /// Skips creating the real YouTube engine (and its wakelock) so widget tests
  /// can pump the video layout without platform views.
  static bool debugDisabled = false;

  /// Stands in for the engine's note binding while [debugDisabled] is on;
  /// its position stream also feeds position saving.
  static NoteTimelineBinding? debugNoteBinding;

  /// Stands in for the controller's value stream while [debugDisabled] is
  /// on, so tests can drive player states and errors.
  static Stream<YoutubePlayerValue>? debugValues;

  /// The position the most recent engine was started at.
  static Duration? debugLastStart;

  /// The message's identity in [soundFocusProvider] while it plays.
  final Object _soundOwner = Object();

  /// This engine's identity in [soundFocusProvider], to tell its own claim
  /// from something else taking the sound.
  Object get soundOwner => _soundOwner;

  Sermon? _sermon;
  YoutubePlayerController? _controller;
  final List<StreamSubscription<Object?>> _subs = [];
  Timer? _watchdog;
  bool _wakelockOn = false;
  bool _disposed = false;

  /// Last position the engine reported (VIDEO timeline), kept so a save
  /// after the bridge is gone still knows where the member was. Zero once the
  /// video ended, so nothing writes the finished point back.
  Duration _position = Duration.zero;
  DateTime? _lastSave;
  bool _recorded = false;

  /// Whether the video has played at all since [start], which decides the
  /// watchdog's limit and message.
  bool _played = false;
  bool _playing = false;
  VideoProblem? _problem;
  Duration _offset = Duration.zero;

  /// Whether [_offset] was checked against the video's length (see
  /// [_checkOffset]) since it was last read from the catalogue.
  bool _offsetChecked = false;
  int _webStartSeconds = 0;

  /// How far past the video's end a message may seem to run before its
  /// start time is judged impossible: the mp3 and the video are encoded
  /// separately, so their lengths differ a little.
  static const Duration offsetSlack = Duration(minutes: 1);

  /// The device engine; null when stopped, on the web and in tests.
  YoutubePlayerController? get controller => _controller;

  /// Why the video will not play, or null.
  VideoProblem? get problem => _problem;

  /// Whether the video is playing (or buffering towards it) right now.
  bool get isPlaying => _playing;

  /// Where the web iframe embed starts; it takes the position as a URL
  /// parameter, so a seek there rebuilds the embed.
  int get webStartSeconds => _webStartSeconds;

  /// Where the message begins inside the running video.
  Duration get offset => _offset;

  /// The last reported position, on the VIDEO timeline.
  Duration get position => _position;

  /// The last reported position, on the AUDIO timeline.
  Duration get audioPosition => toAudio(_position);

  /// Where [sermon]'s message begins inside its video. The audio recording
  /// carries the offset (the yt_ CMS variant does not), so the twin wins.
  Duration offsetFor(Sermon sermon) =>
      (_audioTwinOf(sermon) ?? sermon).videoStart ?? Duration.zero;

  /// Re-reads [offset] for the running message: a video-only variant finds
  /// its audio twin, and the offset it carries, once the library loads.
  void refreshOffset() {
    final sermon = _sermon;
    if (sermon == null) return;
    _offset = offsetFor(sermon);
    _offsetChecked = false;
  }

  /// A video-timeline position mapped onto the audio timeline.
  Duration toAudio(Duration video) {
    final audio = video - _offset;
    return audio.isNegative ? Duration.zero : audio;
  }

  /// An audio-timeline position mapped onto the running video's timeline.
  Duration toVideo(Duration audio) => audio + _offset;

  /// Starts [sermon]'s video at [startAt] (VIDEO timeline).
  void start(Sermon sermon, {required Duration startAt}) {
    debugLastStart = startAt;
    _sermon = sermon;
    _offset = offsetFor(sermon);
    _offsetChecked = false;
    _position = startAt;
    _recorded = false;
    _played = false;
    _watchdog?.cancel();
    _problem = null;
    _lastSave = null;
    if (kIsWeb) {
      // Web renders a direct iframe embed (YoutubeWebEmbed) instead of
      // youtube_player_iframe, whose platform view fails silently in release
      // builds. The embed reports nothing back, so the play is recorded now.
      _webStartSeconds = startAt.inSeconds;
      _recordPlay();
      _notify();
      return;
    }
    if (debugDisabled) {
      _recordPlay();
      final positions = debugNoteBinding?.position;
      if (positions != null) _subs.add(positions.listen(_onPosition));
      final values = debugValues;
      if (values != null) {
        _subs.add(values.listen(_onValue));
        _armWatchdog();
      }
      _notify();
      return;
    }
    final controller = YoutubePlayerController.fromVideoId(
      videoId: sermon.videoId!,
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
    _controller = controller;
    _subs
      ..add(controller.stream.listen(_onValue))
      ..add(
        controller.videoStateStream.listen(
          (state) => _onPosition(state.position),
        ),
      );
    _armWatchdog();
    _notify();
  }

  /// Releases the embed outright: no idle iframe keeps rendering behind an
  /// audio session. Does not save; call [savePosition] first when needed.
  void stop() {
    _watchdog?.cancel();
    _watchdog = null;
    _playing = false;
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    _subs.clear();
    final controller = _controller;
    _controller = null;
    if (controller != null) unawaited(controller.close());
    if (_wakelockOn) {
      _wakelockOn = false;
      unawaited(WakelockPlus.disable());
    }
    _notify();
  }

  /// Starts the video again, in the app, from where it stopped.
  void retry() {
    final sermon = _sermon;
    if (sermon == null) return;
    final at = _position;
    stop();
    start(sermon, startAt: at);
  }

  /// Back to the start of the video.
  void restart() {
    final controller = _controller;
    if (controller == null) return;
    unawaited(controller.seekTo(seconds: 0, allowSeekAhead: true));
  }

  void pause() {
    final controller = _controller;
    if (controller != null) unawaited(controller.pauseVideo());
  }

  void setSpeed(double speed) {
    final controller = _controller;
    if (controller != null) unawaited(controller.setPlaybackRate(speed));
  }

  /// Saves the last reported position into the shared resume point.
  void savePosition() {
    final sermon = _sermon;
    if (sermon == null) return;
    _history.savePosition(sermon, toAudio(_position));
    _lastSave = DateTime.now();
  }

  /// The position to hand to audio, on the AUDIO timeline: a live query when
  /// the bridge is up, else the last reported tick, else null.
  Future<Duration?> handoffPosition() async {
    final controller = _controller;
    if (controller != null) {
      try {
        final seconds = await controller.currentTime;
        final live = Duration(milliseconds: (seconds * 1000).round());
        if (live > Duration.zero) return toAudio(live);
      } catch (_) {
        // Bridge gone (already closed / never loaded): fall through.
      }
    }
    if (_position > Duration.zero) return toAudio(_position);
    return null;
  }

  /// How the notes sheet binds to this engine: positions and seeks on the
  /// AUDIO timeline, since notes share one notepad per message.
  ///
  /// The audio source is fully stopped while video plays, so without this
  /// binding Insert would have no position and a timestamp tap would wake
  /// audio playback underneath the video.
  NoteTimelineBinding? noteBinding() {
    final NoteTimelineBinding? engine;
    if (debugDisabled) {
      engine = debugNoteBinding;
    } else if (kIsWeb) {
      // The iframe embed has no JS bridge: no live position (Insert is
      // unavailable), and a seek recreates the embed at the stamp via the
      // keyed start parameter.
      engine = NoteTimelineBinding(
        seek: (target) async {
          if (_disposed) return;
          _webStartSeconds = target.inSeconds;
          _notify();
        },
      );
    } else {
      final controller = _controller;
      engine = controller == null
          ? null
          : NoteTimelineBinding(
              position: _notePositions(controller),
              seek: (target) => controller.seekTo(
                seconds: target.inMilliseconds / 1000,
                allowSeekAhead: true,
              ),
            );
    }
    if (engine == null || _offset == Duration.zero) return engine;
    final seek = engine.seek;
    return NoteTimelineBinding(
      position: engine.position?.map(toAudio),
      seek: seek == null ? null : (target) => seek(toVideo(target)),
    );
  }

  @override
  void dispose() {
    stop();
    _disposed = true;
    final focus = _soundFocus;
    final owner = _soundOwner;
    scheduleMicrotask(() => focus.release(owner));
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _setProblem(VideoProblem? problem) {
    if (_problem == problem) return;
    _problem = problem;
    _notify();
  }

  /// An embed that never gets going (blocked network, a region lock without
  /// an error code) or one YouTube never delivers (it sits buffering), and a
  /// playing video that falls back to buffering for good, would otherwise
  /// spin forever with no way on. Armed at start and on every buffering;
  /// only real playback, a pause or the end stands it down.
  void _armWatchdog() {
    if (_watchdog?.isActive ?? false) return;
    final played = _played;
    _watchdog = Timer(played ? stallTimeout : startTimeout, () {
      if (_disposed || _problem != null) return;
      _setProblem(played ? VideoProblem.stopped : VideoProblem.stalled);
    });
  }

  void _recordPlay() {
    if (_recorded) return;
    _recorded = true;
    final sermon = _sermon!;
    // The audio recording when there is one: its snapshot carries the audio
    // length and videoStart the shared (audio-timeline) point is measured on.
    _history.recordPlay(_audioTwinOf(sermon) ?? sermon);
  }

  /// Throttled (5 s) save of the position into the shared resume point.
  void _onPosition(Duration position) {
    _position = position;
    final now = DateTime.now();
    final last = _lastSave;
    if (last == null || now.difference(last) >= const Duration(seconds: 5)) {
      _lastSave = now;
      _history.savePosition(_sermon!, toAudio(position));
    }
  }

  /// The message's start inside the video comes from the `t=` of a YouTube
  /// link pasted into the catalogue by hand, and it can be wrong: "Getting
  /// Christmas Right" said 49:46 for a 47-minute message in a 65-minute
  /// video, so Watch opened near the end of the service. Once the video's
  /// length is known, a start the message cannot fit after is pulled back
  /// to the latest one it fits, and the video moves to the same point in
  /// the message. Returns whether it moved.
  bool _checkOffset(Duration videoLength) {
    if (_offsetChecked || videoLength <= Duration.zero) return false;
    _offsetChecked = true;
    final sermon = _sermon;
    if (sermon == null) return false;
    final messageLength = (_audioTwinOf(sermon) ?? sermon).duration;
    if (messageLength == null || messageLength <= Duration.zero) return false;
    final latest = videoLength - messageLength;
    if (_offset <= latest + offsetSlack) return false;
    final inMessage = toAudio(_position);
    _offset = latest.isNegative ? Duration.zero : latest;
    _position = toVideo(inMessage);
    final controller = _controller;
    if (controller != null) {
      unawaited(
        controller.seekTo(
          seconds: _position.inMilliseconds / 1000,
          allowSeekAhead: true,
        ),
      );
    }
    _notify();
    return true;
  }

  void _onValue(YoutubePlayerValue value) {
    // A start past the end can make YouTube report the video ended; that
    // must not mark the message finished.
    if (_checkOffset(value.metaData.duration) &&
        value.playerState == PlayerState.ended) {
      return;
    }
    _syncWakelock(value);
    _playing =
        !value.hasError &&
        (value.playerState == PlayerState.playing ||
            value.playerState == PlayerState.buffering);
    // The video holds the app's one sound while it plays.
    if (value.playerState == PlayerState.playing) {
      _soundFocus.claim(_soundOwner);
    } else if (value.playerState == PlayerState.paused ||
        value.playerState == PlayerState.ended) {
      _soundFocus.release(_soundOwner);
    }
    if (value.hasError) {
      _watchdog?.cancel();
      _setProblem(switch (value.error) {
        YoutubeError.notEmbeddable ||
        YoutubeError.sameAsNotEmbeddable ||
        YoutubeError.sameAsNotEmbeddable2 => VideoProblem.notEmbeddable,
        YoutubeError.videoNotFound ||
        YoutubeError.cannotFindVideo => VideoProblem.unavailable,
        _ => VideoProblem.failed,
      });
      return;
    }
    switch (value.playerState) {
      case PlayerState.playing:
        _played = true;
        _watchdog?.cancel();
        if (!_recorded) {
          _recordPlay();
          final speed = _audio.speed;
          if (speed != 1.0) setSpeed(speed);
        }
        _setProblem(null);
      case PlayerState.paused:
        _watchdog?.cancel();
        savePosition();
      case PlayerState.ended:
        // Forget the last tick too: later saves (dispose, switch, skip) must
        // not write the finished point back over the cleared one.
        _position = Duration.zero;
        _history.markFinished(_sermon!);
        if (_audio.repeatOne) {
          final controller = _controller;
          if (controller != null) {
            unawaited(controller.seekTo(seconds: 0, allowSeekAhead: true));
            unawaited(controller.playVideo());
          }
        }
      case PlayerState.buffering:
        _armWatchdog();
      case PlayerState.cued:
        _watchdog?.cancel();
      case PlayerState.unStarted:
      case PlayerState.unknown:
        break;
    }
  }

  void _syncWakelock(YoutubePlayerValue value) {
    // The test seam has no wakelock plugin behind it.
    if (debugDisabled) return;
    final active =
        value.playerState == PlayerState.playing ||
        value.playerState == PlayerState.buffering;
    if (active == _wakelockOn) return;
    _wakelockOn = active;
    unawaited(WakelockPlus.toggle(enable: active));
  }

  /// The note sheet's position source.
  ///
  /// [YoutubePlayerController.videoStateStream] only ticks while the video is
  /// PLAYING — the iframe clears its update interval on every other state —
  /// and, as a broadcast stream, never replays to a new subscriber. A sheet
  /// opened over a PAUSED video (the natural note-taking moment) would
  /// therefore never see a position and Insert would stay unavailable.
  /// Seed the stream with a one-shot `currentTime` query so the paused case
  /// is covered, then follow the live ticks.
  Stream<Duration> _notePositions(YoutubePlayerController controller) async* {
    try {
      final seconds = await controller.currentTime;
      yield Duration(milliseconds: (seconds * 1000).round());
    } catch (_) {
      // Bridge gone / not ready: fall through to the live stream; Insert
      // waits for the first tick.
    }
    yield* controller.videoStateStream.map((state) => state.position);
  }
}
