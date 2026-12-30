import 'dart:async';
import 'dart:math' as math;

import 'package:audio_session/audio_session.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import 'package:kharis_app/core/constants/http_constants.dart';
import 'package:kharis_app/core/services/cache_service.dart';
import 'package:kharis_app/features/player/data/playback_history.dart';
import 'package:kharis_app/features/player/data/playback_network_lock.dart';
import 'package:kharis_app/features/player/data/playback_queue.dart';
import 'package:kharis_app/features/player/data/time_skip.dart';
import 'package:kharis_app/shared/models/sermon.dart';

export 'package:kharis_app/features/player/data/playback_network_lock.dart';
export 'package:kharis_app/features/player/data/playback_queue.dart';

/// What Autoplay plays after [queue], never one of [declined]; null when
/// nothing is related enough.
typedef PickNext = Sermon? Function(PlaybackQueue queue, Set<String> declined);

/// A playback load that failed, carried with the sermon it belongs to so a
/// banner never outlives the message it describes.
@immutable
class PlaybackFailure {
  const PlaybackFailure({required this.sermonId, required this.message});

  /// [Sermon.id] the failure belongs to.
  final String sermonId;

  /// Member-facing explanation, ready to render.
  final String message;

  @override
  bool operator ==(Object other) =>
      other is PlaybackFailure &&
      other.sermonId == sermonId &&
      other.message == message;

  @override
  int get hashCode => Object.hash(sermonId, message);
}

/// Wraps [AudioPlayer] (just_audio) with a sermon-aware, queue-aware API.
///
/// Lifecycle: create once, dispose when the owning scope is destroyed.
/// The Riverpod provider calls [dispose] via [ref.onDispose].
///
/// Queue: a [PlaybackQueue] holds what the member added, then the rest of the
/// list they launched from, then one message Autoplay picks. The native player
/// holds a window of that queue (the current message and its neighbours) as the
/// player's playlist, so a finished message advances on its own. The window
/// grows at its edges as the member moves, never reloading the message on air.
/// The OS media controls (notification, lock screen, CarPlay) drive this
/// service through
/// `KharisAudioHandler`.
///
/// Playback resume: position is persisted through [PlaybackHistory] every
/// ~5 s while playing and immediately on pause/stop/skip/dispose. [play]
/// starts at an explicit `startAt` or the saved resume point, a few seconds
/// earlier after a break ([PlaybackHistory.pickUpPoint]). A message is
/// finished only when it plays to its end, or when the member moves on from
/// its closing [finishWindow]; leaving it anywhere else keeps its place.
///
/// Failures: [play] never throws. It returns whether playback started, and a
/// load or mid-stream failure is recorded on [failure] / [failureStream] so
/// the UI can show it and offer [retry]. Every failed load releases the
/// native player, and [resume] reloads when there is nothing live to resume.
class AudioPlayerService {
  /// [history] is the app's shared [PlaybackHistory] so list rows hear about
  /// positions this engine saves; a private one is made when omitted.
  /// [localAudio] names the file a message's audio was downloaded to, or null
  /// when it was not: a downloaded message plays from that file, the rest
  /// stream.
  ///
  /// [networkLock] keeps the Wi-Fi radio awake while a stream plays; the
  /// platform one by default.
  ///
  /// [pickNext] chooses what Autoplay plays once the queue runs out; without
  /// it playback stops there.
  ///
  /// [interruptions] and [becomingNoisy] stand in for the audio session's
  /// own streams (tests); see [interrupted].
  AudioPlayerService(
    this._cache, {
    PlaybackHistory? history,
    this._localAudio,
    this._pickNext,
    PlaybackNetworkLock? networkLock,
    Stream<AudioInterruptionEvent>? interruptions,
    Stream<void>? becomingNoisy,
  }) : _history = history ?? PlaybackHistory(_cache),
      _networkLock = networkLock ?? PlaybackNetworkLock.platform(),
      _player = AudioPlayer(
        // Send the Cloudflare-passing browser UA natively — ExoPlayer's
        // setUserAgent on Android, AVURLAssetHTTPUserAgentKey on iOS — by
        // opting out of just_audio's header proxy. That proxy re-serves the
        // stream from plain `http://127.0.0.1:<port>`, which iOS App
        // Transport Security blocks unless the app ships
        // NSAllowsArbitraryLoads, so every header-bearing load stalled on
        // device. Native headers keep the request HTTPS end to end.
        userAgent: kBrowserUserAgent,
        useProxyForRequestHeaders: false,
        // Handled here instead ([_onInterruption]), so a short interruption
        // never reads as a pause to the OS.
        handleInterruptions: false,
        // Android: hand decoding to the device's low-power audio DSP where it
        // can take it, so the CPU sleeps between large buffers. Without it a
        // Galaxy S21 spent about 27% of a core decoding a 64 kbps MP3 in the
        // background, and Samsung killed the app for excessive CPU. Speed
        // changes must still work, or ExoPlayer stays off offload.
        androidAudioOffloadPreferences: const AndroidAudioOffloadPreferences(
          audioOffloadMode: AndroidAudioOffloadMode.enabled,
          isSpeedChangeSupportRequired: true,
        ),
      ) {
    _setupListeners();
    unawaited(_configureSession());
    unawaited(_listenToSession(interruptions, becomingNoisy));
    final speed = _savedSpeed();
    if (speed != 1.0) unawaited(_player.setSpeed(speed));
    _autoplay =
        _cache.getPreference<Object?>(autoplayPreferenceKey, null) != false;
  }

  /// Preference key of the persisted Autoplay setting (on unless set off).
  static const String autoplayPreferenceKey = 'playback_autoplay';

  /// Whether a related message plays once the queue runs out.
  late bool _autoplay;
  final StreamController<bool> _autoplayController =
      StreamController<bool>.broadcast();

  /// A source that never answers leaves just_audio parked on
  /// [ProcessingState.loading] forever, so every load is bounded.
  static const Duration _loadTimeout = Duration(seconds: 25);

  /// Preference key of the persisted playback speed.
  static const String speedPreferenceKey = 'playback_speed';

  final AudioPlayer _player;
  final CacheService _cache;
  final PlaybackHistory _history;
  final Uri? Function(Sermon sermon)? _localAudio;
  final PickNext? _pickNext;

  /// Autoplay picks the member took off the queue: not offered again.
  final Set<String> _declinedPicks = {};
  Sermon? _currentSermon;

  /// The list playback was launched from, positioned on [_currentSermon].
  PlaybackQueue? _queue;

  /// Whether the native playlist holds a window of [_queue], and the queue
  /// index of its first item. The playlist is always the contiguous slice
  /// `_queue.items[_windowStart ..]`.
  bool _hasWindow = false;
  int _windowStart = 0;

  /// Skips on their way to the native player ([_moveTo]). The queue is
  /// already on the new message, so index events meanwhile describe the one
  /// being left and [_onNativeIndex] ignores them.
  int _movesInFlight = 0;

  /// Incremented per skip, so of several quick ones only the last seeks.
  int _moveToken = 0;

  /// The last edit of the native window; see [_inTurn].
  Future<void> _windowEdits = Future.value();
  int _editsPending = 0;

  /// Incremented per load request. A load whose token is stale has been
  /// superseded (the member picked another message) and must not touch state.
  int _loadToken = 0;

  /// Loads in progress; their errors are reported by [_loadSource], so the
  /// mid-stream error channel stays quiet meanwhile.
  int _loadsInFlight = 0;

  /// Where the load in flight is taking the message. The engine reads 0:00
  /// until a load is ready, so the player showed the start for a moment
  /// whenever a dropped stream reloaded or a message reopened mid-way.
  /// [position] and [positionStream] report this instead meanwhile.
  Duration? _loadingTo;

  /// Where the member asked to go while a load was in flight; see [seek].
  Duration? _seekOnceLoaded;

  /// Where the silent recovery after a mid-stream failure started, while it
  /// is on probation: a second failure before playback has run
  /// [_recoveryProof] past it is reported instead of retried again.
  Duration? _recoveredFrom;

  /// Set while a dropped stream is being reloaded silently ([recovering]).
  bool _recovering = false;
  final StreamController<bool> _recoveringController =
      StreamController<bool>.broadcast();

  /// Set while a call, an alarm or another app's short sound has paused
  /// playback and will hand it back ([interrupted]).
  bool _interrupted = false;
  final StreamController<bool> _interruptedController =
      StreamController<bool>.broadcast();

  /// Holds the Wi-Fi radio awake while a stream plays (Android).
  final PlaybackNetworkLock _networkLock;

  /// The last position the engine reported while it held a live source, the
  /// message it belongs to and that message's length. A fatal error idles
  /// the player and just_audio's idle stand-in reports 0:00, so recovery
  /// cannot read [AudioPlayer.position] once the error lands.
  (String, Duration, Duration?)? _livePosition;

  final StreamController<PlaybackFailure?> _failureController =
      StreamController<PlaybackFailure?>.broadcast();
  PlaybackFailure? _failure;

  final StreamController<PlaybackQueue?> _queueController =
      StreamController<PlaybackQueue?>.broadcast();

  /// Tracks last time a position was persisted; avoids hammering Hive.
  DateTime? _lastPositionSave;

  final List<StreamSubscription<Object?>> _subscriptions = [];

  /// Armed while the engine is buffering with playback on; see [stallTimeout].
  Timer? _stallTimer;

  /// How long playback may sit buffering before it counts as a dropped
  /// stream. just_audio ignores iOS's "playback stalled" notification, so a
  /// stream that stops delivering left the player loading forever.
  @visibleForTesting
  static Duration stallTimeout = const Duration(seconds: 20);

  // ── Private helpers ────────────────────────────────────────────────────────

  void _setupListeners() {
    // Throttle-save position every ~5 s while actively playing.
    _subscriptions.add(
      _player.positionStream.listen((pos) {
        final sermon = _onAir;
        if (sermon == null) return;
        final state = _player.processingState;
        if (state != ProcessingState.idle && state != ProcessingState.loading) {
          _livePosition = (sermon.id, pos, _player.duration);
        }
        // Once the message has ended it is marked finished; a position
        // arriving after that must not save its end as a resume point.
        if (!_player.playing || state == ProcessingState.completed) return;
        final recoveredFrom = _recoveredFrom;
        if (recoveredFrom != null && pos >= recoveredFrom + _recoveryProof) {
          _recoveredFrom = null;
        }
        final now = DateTime.now();
        final last = _lastPositionSave;
        if (last == null ||
            now.difference(last) >= const Duration(seconds: 5)) {
          _lastPositionSave = now;
          _history.savePosition(sermon, pos);
        }
      }, onError: _ignore),
    );

    // Save on pause; finish on natural completion.
    _subscriptions.add(
      _player.playerStateStream.listen((state) {
        _watchForStall(state);
        _updateNetworkLock(state);
        final sermon = _currentSermon;
        if (sermon == null) return;
        if (state.processingState == ProcessingState.completed) {
          // Only the message the engine actually played to its end. A load
          // replacing the sources is not an ending.
          final ended = _onAir;
          if (ended != null && !_endingSeen) {
            _endingSeen = true;
            _onEnded(ended);
          }
          return;
        }
        _endingSeen = false;
        // The engine is the ground truth: once this message is ready and
        // playing, any failure recorded for it (a load that beat its
        // timeout late, a stream that dropped and recovered) is stale. Left
        // up, the banner covered the player's actions over working audio.
        if (state.playing &&
            state.processingState == ProcessingState.ready &&
            _loadsInFlight == 0 &&
            _failure?.sermonId == sermon.id) {
          _setFailure(null);
        }
        if (!state.playing) _saveCurrentPosition();
      }, onError: _ignore),
    );

    // Errors that surface after a successful load (connection dropped
    // mid-stream, next item unplayable). just_audio 0.10 reports these on
    // errorStream; playbackEventStream no longer carries errors, so listening
    // there left a silent player with a Pause button.
    _subscriptions.add(_player.errorStream.listen(_onStreamError));

    // The native player moves on its own when a message plays to its end.
    _subscriptions.add(_player.currentIndexStream.listen(_onNativeIndex));

    // Learn lengths the catalogue lacks, so "Continue listening" can draw
    // progress for them later.
    _subscriptions.add(
      _player.durationStream.listen((duration) {
        final sermon = _currentSermon;
        if (sermon == null || duration == null) return;
        // Only once the native player is on this message, never the outgoing
        // one's length mid-skip.
        if (_sermonAtNative(_player.currentIndex)?.id != sermon.id) return;
        _history.rememberDuration(sermon, duration);
      }, onError: _ignore),
    );
  }

  static void _ignore(Object _) {}

  /// just_audio's code for an operation another one cut short ('Connection
  /// aborted' when a load replaces the source). errorStream carries it as a
  /// plain [PlayerException]; playback itself never failed.
  static const int _interruptedErrorCode = 10000000;

  /// Healthy playback a silent recovery must reach before another drop
  /// earns its own silent retry.
  static const Duration _recoveryProof = Duration(seconds: 10);

  /// Moving on from a message this close to its end counts as finishing it.
  static const Duration finishWindow = Duration(seconds: 30);

  /// Spoken-word session: ducks for navigation prompts, pauses for calls.
  /// just_audio's own `handleInterruptions` (on by default) does the pausing,
  /// resuming and headphone-unplug handling against this configuration.
  Future<void> _configureSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.speech());
    } catch (_) {
      // No audio session on this platform (tests, web): nothing to configure.
    }
  }

  Future<void> _listenToSession(
    Stream<AudioInterruptionEvent>? interruptions,
    Stream<void>? becomingNoisy,
  ) async {
    if (interruptions == null || becomingNoisy == null) {
      try {
        final session = await AudioSession.instance;
        interruptions ??= session.interruptionEventStream;
        becomingNoisy ??= session.becomingNoisyEventStream;
      } catch (_) {
        // No audio session on this platform (tests, web).
      }
    }
    if (_interruptedController.isClosed) return;
    if (interruptions != null) {
      _subscriptions.add(interruptions.listen(_onInterruption));
    }
    if (becomingNoisy != null) {
      _subscriptions.add(becomingNoisy.listen((_) => _onBecomingNoisy()));
    }
  }

  /// A phone call, an alarm or another app's short sound pauses playback
  /// for as long as it lasts, then hands it back. (A message chime asks
  /// other apps to duck; the speech session pauses instead, so the words
  /// are not lost under it.)
  ///
  /// While such an interruption holds the message, [interrupted] is set and
  /// the OS keeps reading it as playing (buffering), never paused:
  /// audio_service takes the foreground service down on a paused edge and
  /// Android 12+ refuses to bring it back from the background. The message
  /// then played on as an ordinary background app until Android froze it,
  /// a minute or two after the first chime with the screen locked, and only
  /// opening the app unfroze it (tester report, Dec 2026).
  ///
  /// A permanent loss (another app starts playing) is a real pause.
  void _onInterruption(AudioInterruptionEvent event) {
    if (event.begin) {
      switch (event.type) {
        case AudioInterruptionType.pause:
          if (!_player.playing) return;
          // Before the pause, so the OS never sees it without the flag.
          _setInterrupted(true);
          unawaited(_safely(_player.pause()));
        case AudioInterruptionType.unknown:
          _setInterrupted(false);
          if (_player.playing) unawaited(_safely(_player.pause()));
        case AudioInterruptionType.duck:
          // The speech session turns ducks into pauses; nothing to do.
          break;
      }
      return;
    }
    if (event.type == AudioInterruptionType.duck) return;
    if (event.type == AudioInterruptionType.pause && _interrupted) {
      // After a long call the message picks up a little earlier.
      unawaited(_rewindAfterBreak());
      // play() raises the playing flag synchronously, so clearing the flag
      // after it leaves no paused moment either.
      unawaited(_safely(_player.play()));
    }
    _setInterrupted(false);
  }

  /// Headphones unplugged or Bluetooth gone: pause, so the message does not
  /// carry on out of the phone's speaker.
  void _onBecomingNoisy() {
    if (_player.playing) unawaited(pause());
  }

  void _setInterrupted(bool interrupted) {
    if (_interrupted == interrupted) return;
    _interrupted = interrupted;
    _updateNetworkLock();
    if (!_interruptedController.isClosed) {
      _interruptedController.add(interrupted);
    }
  }

  double _savedSpeed() {
    final value = _cache.getPreference<Object?>(speedPreferenceKey, null);
    return value is num && value > 0 ? value.toDouble() : 1.0;
  }

  /// [_currentSermon] while the native player is really on it, else null.
  ///
  /// Null while a load replaces the sources: the new playlist is already in
  /// place but the index, position and state still describe the outgoing
  /// message, which just_audio even reports as an auto-advance. Null too
  /// for the moment between the native player moving on and the service
  /// following it. Positions and endings are only ever attributed to this.
  Sermon? get _onAir {
    final sermon = _currentSermon;
    if (sermon == null || _loadsInFlight > 0) return null;
    return _sermonAtNative(_player.currentIndex)?.id == sermon.id
        ? sermon
        : null;
  }

  static bool _inClosingStretch(Duration position, Duration? duration) =>
      duration != null &&
      duration > Duration.zero &&
      position >= duration - finishWindow;

  /// Holds the Wi-Fi lock while a stream (not a downloaded file) is playing
  /// or being recovered, and releases it otherwise.
  void _updateNetworkLock([PlayerState? state]) {
    final sermon = _currentSermon;
    final streaming = sermon != null && _localAudio?.call(sermon) == null;
    final playing =
        (state?.playing ?? _player.playing) &&
        (state?.processingState ?? _player.processingState) !=
            ProcessingState.completed;
    _networkLock.hold(streaming && (playing || _recovering || _interrupted));
  }

  void _setRecovering(bool recovering) {
    if (_recovering == recovering) return;
    _recovering = recovering;
    _updateNetworkLock();
    if (!_recoveringController.isClosed) {
      _recoveringController.add(recovering);
    }
  }

  void _saveCurrentPosition() {
    // Mid-recovery the engine is idle and its position is not the member's;
    // the point the stream stopped at is already saved.
    if (_recovering) return;
    final sermon = _onAir;
    if (sermon == null) return;
    // An ended message is already marked finished, with no resume point.
    if (_player.processingState == ProcessingState.completed) return;
    _history.savePosition(sermon, _player.position);
    _lastPositionSave = DateTime.now();
  }

  /// Whether the ending the engine reports has been dealt with. It is told
  /// again when a call or a tap pauses the ended player, and [_onEnded] would
  /// take that for the message ending at the same place twice.
  bool _endingSeen = false;

  /// Where a message ended well short of its length, until it gets past there.
  (String, Duration)? _endedEarly;

  /// [sermon] stopped at what the engine calls its end. A stream cut short
  /// ends the same way, so far from the end its place is kept. Ending at
  /// that same place again means it is the end: the length was a wrong
  /// estimate.
  void _onEnded(Sermon sermon) {
    final at = _player.position;
    final length = _player.duration ?? sermon.duration;
    final before = _endedEarly;
    final again =
        before != null &&
        before.$1 == sermon.id &&
        (at - before.$2).abs() < _recoveryProof;
    if (length == null ||
        at <= PlaybackHistory.resumeFloor ||
        _inClosingStretch(at, length) ||
        again) {
      _endedEarly = null;
      _history.markFinished(sermon);
      return;
    }
    _endedEarly = (sermon.id, at);
    _history.savePosition(sermon, at);
    _lastPositionSave = DateTime.now();
  }

  /// Whether the message on air stopped short of its end ([_onEnded]), so
  /// Play reloads it from there instead of starting it over.
  bool get _stoppedShort =>
      _endedEarly != null && _endedEarly!.$1 == _currentSermon?.id;

  /// The member is moving from the message on air to another one: it is
  /// finished when they leave it in its closing [finishWindow], otherwise
  /// its place is kept for "Continue listening".
  void _leaveOnAir() {
    final sermon = _onAir;
    if (sermon == null) return;
    _leave(sermon, _player.position, _player.duration ?? sermon.duration);
  }

  void _leave(Sermon sermon, Duration position, Duration? duration) {
    if (_inClosingStretch(position, duration)) {
      _history.markFinished(sermon);
    } else {
      _history.savePosition(sermon, position);
    }
    _lastPositionSave = DateTime.now();
  }

  void _onStreamError(Object error, [StackTrace? _]) {
    if (_recovering) return;
    if (_loadsInFlight > 0 || error is PlayerInterruptedException) return;
    if (error is PlayerException && error.code == _interruptedErrorCode) {
      return;
    }
    final sermon = _currentSermon;
    final queue = _queue;
    if (sermon == null || queue == null) return;
    final live = _livePosition;
    final at = live != null && live.$1 == sermon.id ? live.$2 : Duration.zero;
    _history.savePosition(sermon, at);
    _lastPositionSave = DateTime.now();
    unawaited(_recoverFromStreamError(sermon, queue, at));
  }

  /// Waits before each silent reload of a dropped stream: the first at once,
  /// the rest spaced out so a Wi-Fi to mobile handover or a train between
  /// stations (often 10-60 s) is ridden out instead of reported.
  @visibleForTesting
  static List<Duration> recoveryBackoff = const [
    Duration.zero,
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 30),
  ];

  /// A dropped stream is reloaded silently, in the same queue, from where
  /// it stopped, retrying on [recoveryBackoff]. If every reload fails, or the
  /// stream drops again before a reload has proven itself, the player is
  /// paused and the member told; [retry] picks up from the saved position.
  ///
  /// While this runs, [recovering] is set and the OS controls read as
  /// buffering, never paused: on Android a paused edge demotes the media
  /// foreground service and drops its wake lock, and promoting it again from
  /// the lock screen is refused on Android 12+. The next blip then stopped
  /// playback for good, minutes after the screen locked.
  ///
  /// A member action (play, pause, stop, skip) supersedes the recovery.
  ///
  /// The pause matters on Android: a fatal error idles ExoPlayer while
  /// just_audio still reports `playing`, which left Pause showing over a
  /// stopped player under the banner.
  Future<void> _recoverFromStreamError(
    Sermon sermon,
    PlaybackQueue queue,
    Duration at,
  ) async {
    if (_recoveredFrom == null) {
      _recoveredFrom = at;
      final token = ++_loadToken;
      _setRecovering(true);
      for (final wait in recoveryBackoff) {
        if (wait > Duration.zero) {
          await Future<void>.delayed(wait);
          if (token != _loadToken) return;
        }
        final loaded = await _loadSource(
          queue,
          token,
          initialPosition: at,
          report: false,
        );
        // Superseded: the member's own action owns the player now.
        if (token != _loadToken) return;
        if (loaded) {
          // Cleared only once just_audio says playing again (its play()
          // raises the flag synchronously), so the OS never sees a pause.
          if (await _startEngine(token)) _setRecovering(false);
          return;
        }
      }
      _setRecovering(false);
    }
    await _safely(_player.pause());
    // Pin the resume point to where the stream stopped (a failed engine's
    // own position is not to be trusted), so [retry] picks up there.
    _history.savePosition(sermon, at);
    _setFailure(
      PlaybackFailure(
        sermonId: sermon.id,
        message:
            'Playback stopped unexpectedly. Check your connection and tap '
            'retry to pick up where you left off.',
      ),
    );
  }

  void _emitQueue() {
    if (!_queueController.isClosed) _queueController.add(_queue);
    _saveQueue();
  }

  /// Preference key of the queue saved for the next launch.
  static const String queuePreferenceKey = 'playback_queue';

  /// The most messages kept either side of the current one when the queue is
  /// saved, so a long list launched from the whole archive stays small.
  static const int _savedEarlier = 20;
  static const int _savedUpNext = 80;

  /// Saves the queue so the next launch restores it with the mini player
  /// ([loadPaused]). Clearing it (stop) keeps the last one: the restore
  /// brings back the last message played, and its queue comes with it.
  void _saveQueue() {
    final queue = _queue;
    if (queue == null) return;
    final from = math.max(0, queue.index - _savedEarlier);
    final to = math.min(queue.items.length, queue.index + 1 + _savedUpNext);
    _cache.cachePreference(queuePreferenceKey, {
      'current': queue.current.id,
      'items': [for (var i = from; i < to; i++) queue.items[i].toJson()],
      'queued': math.min(queue.queued, _savedUpNext),
      'picked': queue.picked && to == queue.items.length,
      'title': ?queue.title,
    });
  }

  /// The message the saved queue is on: what to bring back at launch, with
  /// its queue. Null when none was saved.
  Sermon? get savedMessage {
    final raw = _cache.getPreference<Object?>(queuePreferenceKey, null);
    if (raw is! Map) return null;
    final items = raw['items'];
    if (items is! List) return null;
    for (final json in items) {
      if (json is! Map || json['id'] != raw['current']) continue;
      try {
        return Sermon.fromJson(Map<String, dynamic>.from(json));
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  /// The queue saved around [sermon], or [sermon] alone when there is none.
  ///
  /// One saved before queues said which messages the member added held the
  /// whole library, so it is left behind.
  PlaybackQueue _savedQueueAround(Sermon sermon) {
    final alone = PlaybackQueue.from(sermon);
    final raw = _cache.getPreference<Object?>(queuePreferenceKey, null);
    if (raw is! Map || raw['current'] != sermon.id) return alone;
    final items = raw['items'];
    final queued = raw['queued'];
    final title = raw['title'];
    if (items is! List || queued is! int) return alone;
    try {
      final messages = [
        for (final json in items)
          if (json is Map) Sermon.fromJson(Map<String, dynamic>.from(json)),
      ];
      final pick = raw['picked'] == true ? messages.removeLast() : null;
      final queue = PlaybackQueue.from(
        sermon,
        messages,
        null,
        title is String ? title : null,
      );
      return queue
          .marking({for (final s in queue.upNext.take(queued)) s.id})
          .withPick(pick);
    } catch (_) {
      // A snapshot from an older model that no longer parses: no queue.
      return alone;
    }
  }

  // ── Accessors ──────────────────────────────────────────────────────────────

  Sermon? get currentSermon => _currentSermon;

  /// Current playback position, for handing the timeline to another engine.
  Duration get position => _loadingTo ?? _player.position;

  /// The queue playback was launched from, or null when nothing is loaded.
  PlaybackQueue? get queue => _queue;

  /// Emits on every queue move, edit and replacement, including the clear to
  /// null.
  Stream<PlaybackQueue?> get queueStream => _queueController.stream;

  /// The ids the native player holds right now, in order: the window of the
  /// queue it can advance through on its own.
  @visibleForTesting
  List<Object?> get nativeWindow => [
    for (final source in _player.sequence) source.tag,
  ];

  /// The load failure the member still needs to see, or null when the last
  /// load succeeded. Read this to seed a widget that mounts after the failure.
  PlaybackFailure? get failure => _failure;

  /// Emits on every failure transition, including the clear back to null.
  Stream<PlaybackFailure?> get failureStream => _failureController.stream;

  /// Whether a dropped stream is being reloaded silently. Playback is still
  /// on as far as the member is concerned: the OS controls show buffering.
  bool get recovering => _recovering;

  /// Emits on every [recovering] transition.
  Stream<bool> get recoveringStream => _recoveringController.stream;

  /// Whether a call, an alarm or another app's short sound has paused the
  /// message and will hand it back; see [_onInterruption]. The OS keeps
  /// reading the message as playing meanwhile.
  bool get interrupted => _interrupted;

  /// Emits [interrupted] whenever it changes.
  Stream<bool> get interruptedStream => _interruptedController.stream;

  Stream<PlayerState> get playerStateStream => _player.playerStateStream;
  Stream<Duration> get positionStream =>
      _player.positionStream.map((engine) => _loadingTo ?? engine);
  Stream<Duration?> get durationStream => _player.durationStream;

  /// Raw engine events, for mirroring playback onto the OS media controls.
  Stream<PlaybackEvent> get playbackEventStream => _player.playbackEventStream;
  bool get playing => _player.playing;
  ProcessingState get processingState => _player.processingState;
  Duration get bufferedPosition => _player.bufferedPosition;

  /// The length of the message on air once the engine knows it; null
  /// meanwhile, never the outgoing message's length mid-skip.
  Duration? get duration => _onAir == null ? null : _player.duration;

  /// The playback rate, persisted across launches.
  double get speed => _player.speed;
  Stream<double> get speedStream => _player.speedStream;

  /// Whether a related message plays once the queue runs out. Persisted; on
  /// by default.
  bool get autoplay => _autoplay;

  /// Emits [autoplay] whenever it changes.
  Stream<bool> get autoplayStream => _autoplayController.stream;

  /// Whether the current message repeats when it ends.
  bool get repeatOne => _player.loopMode == LoopMode.one;
  Stream<bool> get repeatOneStream =>
      _player.loopModeStream.map((mode) => mode == LoopMode.one);

  // ── Source management ──────────────────────────────────────────────────────

  /// One queue entry as a native source, tagged with its [Sermon.id]: the
  /// downloaded file when there is one, else the stream.
  ///
  /// The browser User-Agent the host demands is set once on the [AudioPlayer],
  /// so no per-source headers are needed (and no header proxy is engaged).
  AudioSource _child(Sermon sermon) => AudioSource.uri(
    _localAudio?.call(sermon) ?? Uri.parse(sermon.audioUrl),
    tag: sermon.id,
  );

  /// The queue entry behind native index [nativeIndex], matched by tag id so
  /// a window that shifted under an insert still resolves correctly.
  Sermon? _sermonAtNative(int? nativeIndex) {
    final queue = _queue;
    final sequence = _player.sequence;
    if (queue == null || nativeIndex == null) return null;
    if (nativeIndex < 0 || nativeIndex >= sequence.length) return null;
    final tag = sequence[nativeIndex].tag;
    for (final sermon in queue.items) {
      if (sermon.id == tag) return sermon;
    }
    return null;
  }

  void _onNativeIndex(int? nativeIndex) {
    final queue = _queue;
    // Mid-load the sequence already shows the new window while the index
    // still points into the old one; the load itself positions the queue.
    if (queue == null ||
        !_hasWindow ||
        _loadsInFlight > 0 ||
        _movesInFlight > 0 ||
        _shiftingEdits > 0) {
      return;
    }
    final sermon = _sermonAtNative(nativeIndex);
    if (sermon == null) return;
    final index = queue.items.indexWhere((s) => s.id == sermon.id);
    _windowStart = index - nativeIndex!;
    if (index == queue.index) return;

    final left = _currentSermon;
    final live = _livePosition;
    if (left != null && live != null && live.$1 == left.id) {
      final length = live.$3 ?? left.duration;
      if (length != null && !_inClosingStretch(live.$2, length)) {
        // Not an ending: on iOS, AVQueuePlayer drops a message whose stream
        // failed mid-play and starts the next one, and just_audio reports
        // that as an ordinary move (it ignores the "failed to play to end"
        // notification). Following it skipped members to another message
        // a few seconds in. Recover the message they were listening to.
        _history.savePosition(left, live.$2);
        _lastPositionSave = DateTime.now();
        unawaited(_recoverFromStreamError(left, queue, live.$2));
        return;
      }
      // The engine moved on by itself at the end of a message.
      _leave(left, live.$2, length);
    }
    _queue = _withPick(queue.moveTo(index));
    _currentSermon = sermon;
    _lastPositionSave = null;
    _recoveredFrom = null;
    _setFailure(null);
    _emitQueue();
    _history.recordPlay(sermon);
    // Auto-advance lands at 0:00; pick the message up where the member left
    // it, like a tap in the app would.
    final resume = _history.pickUpPoint(sermon);
    if (resume != null) unawaited(_safely(_player.seek(resume)));
    unawaited(_safely(_syncWindow()));
  }

  void _watchForStall(PlayerState state) {
    final stalled =
        state.playing && state.processingState == ProcessingState.buffering;
    if (!stalled) {
      _stallTimer?.cancel();
      _stallTimer = null;
      return;
    }
    _stallTimer ??= Timer(stallTimeout, () {
      _stallTimer = null;
      if (!_player.playing ||
          _player.processingState != ProcessingState.buffering) {
        return;
      }
      _onStreamError(TimeoutException('Stream stalled', stallTimeout));
    });
  }

  /// Keeps a neighbour on each side of the current message in the native
  /// window, so a finished message always has the next one to advance to.
  /// Only appends or prepends: the message on air is never touched.
  Future<void> _extendWindow() async {
    final queue = _queue;
    if (!_hasWindow || queue == null) return;
    final end = _windowStart + _player.audioSources.length;
    // With the sleep timer holding at the end the next message is not lined
    // up, so the engine stops at the end of this one. Next still reaches it
    // with a fresh load.
    if (_linesUpNext &&
        queue.hasNext &&
        queue.index + 1 >= end &&
        end < queue.items.length) {
      await _player.addAudioSource(_child(queue.items[end]));
    }
    if (queue.hasPrevious && queue.index <= _windowStart && _windowStart > 0) {
      // Shift first: the native index bump this insert causes must resolve
      // against the new start.
      _windowStart -= 1;
      await _whileShifting(
        () => _player.insertAudioSource(0, _child(queue.items[_windowStart])),
        landsAt: (_player.currentIndex ?? 0) + 1,
      );
    }
  }

  /// Whether the native window is still a contiguous slice of [_queue] (it
  /// may not be after a queue edit). Re-derives [_windowStart] when it is.
  bool _windowMatchesQueue() {
    final queue = _queue;
    final sequence = _player.sequence;
    if (queue == null || sequence.isEmpty) return false;
    final start = queue.items.indexWhere((s) => s.id == sequence.first.tag);
    if (start < 0 || start + sequence.length > queue.items.length) {
      return false;
    }
    for (var i = 0; i < sequence.length; i++) {
      if (queue.items[start + i].id != sequence[i].tag) return false;
    }
    _windowStart = start;
    return true;
  }

  /// Runs [edit] once every earlier edit of the native window has finished.
  ///
  /// Each edit takes several platform calls and works out its indexes first.
  /// Two at once (quick taps on Next, a removal while a skip lands) cut the
  /// window at the other's old indexes, and the phone then played a message
  /// other than the one the app, the queue and the notification named.
  Future<void> _inTurn(Future<void> Function() edit) {
    _editsPending++;
    final run = _windowEdits
        .then((_) => edit())
        .whenComplete(() => _editsPending--);
    _windowEdits = _safely(run);
    return run;
  }

  /// Brings the native window in line with [_queue] after an edit: grows it
  /// when it is still a slice of the queue, else rebuilds the neighbours.
  /// The message on air is never reloaded. A load syncs its own window
  /// ([loading]), so an edit whose turn comes during one leaves it alone.
  Future<void> _syncWindow({bool loading = false}) => _inTurn(() async {
    if (!_hasWindow || _player.currentIndex == null) return;
    if (!loading && _loadsInFlight > 0) return;
    // A skip on its way brings the window round itself once it lands.
    if (_movesInFlight > 0) return;
    if (_windowMatchesQueue()) {
      await _extendWindow();
    } else {
      await _rebuildWindow();
    }
  });

  /// Replaces the neighbours around the message on air with those of a new
  /// queue, without reloading it. Used when the member re-taps the playing
  /// message from a different list.
  Future<void> _rebuildWindow() async {
    final queue = _queue;
    if (!_hasWindow || queue == null) return;
    final nativeIndex = _player.sequence.indexWhere(
      (source) => source.tag == queue.current.id,
    );
    if (nativeIndex < 0) return;
    final length = _player.audioSources.length;
    final token = _loadToken;
    if (nativeIndex + 1 < length) {
      await _player.removeAudioSourceRange(nativeIndex + 1, length);
    }
    if (token != _loadToken) return;
    if (nativeIndex > 0) {
      await _whileShifting(
        () => _player.removeAudioSourceRange(0, nativeIndex),
        landsAt: 0,
      );
    }
    if (token != _loadToken) return;
    // The queue may have changed again since: what is left is the message on
    // air alone, wherever it sits now.
    if (!_windowMatchesQueue()) return;
    await _extendWindow();
  }

  /// Window edits in progress that move the message on air to another
  /// native index (an insert or removal before it). just_audio shows the new
  /// sequence before the platform reports the shifted index, so an index
  /// event meanwhile names the wrong message; [_onNativeIndex] ignores them.
  int _shiftingEdits = 0;

  /// [landsAt] is where the message on air ends up: the next edit must not
  /// start from the old index, so this waits (briefly) to be told of it.
  Future<void> _whileShifting(
    Future<void> Function() edit, {
    required int landsAt,
  }) async {
    _shiftingEdits++;
    try {
      await edit();
      if (_player.currentIndex != landsAt) {
        await _player.currentIndexStream
            .firstWhere((i) => i == landsAt)
            .timeout(_shiftTimeout, onTimeout: () => null);
      }
    } finally {
      _shiftingEdits--;
    }
  }

  static const Duration _shiftTimeout = Duration(milliseconds: 500);

  static Future<void> _safely(Future<void> work) => work.catchError((Object _) {
    /* reported via the event stream */
  });

  void _setFailure(PlaybackFailure? failure) {
    if (_failure == failure) return;
    _failure = failure;
    if (!_failureController.isClosed) _failureController.add(failure);
  }

  /// Prepares the queue window around [queue.current] within [_loadTimeout],
  /// positioned at [initialPosition].
  ///
  /// Returns false when the source could not be prepared; a member-facing
  /// [PlaybackFailure] is recorded unless this load was superseded by a newer
  /// one, in which case the newer load owns the player and its own outcome.
  Future<bool> _loadSource(
    PlaybackQueue queue,
    int token, {
    Duration? initialPosition,
    bool report = true,
  }) async {
    final start = math.max(0, queue.index - 1);
    final end = math.min(
      queue.items.length,
      queue.index + (_linesUpNext ? 2 : 1),
    );
    final starting = Object();
    if (_engineStart != null) {
      // Called off first: see [_engineStart].
      _engineStart = starting;
      await _release();
      if (token != _loadToken) {
        if (identical(_engineStart, starting)) _engineStart = null;
        return false;
      }
    }
    _closedFromPhone = false;
    _hasWindow = true;
    _windowStart = start;

    _engineStart = _player.processingState == ProcessingState.idle
        ? starting
        : null;
    _loadsInFlight++;
    _loadingTo = initialPosition;
    _seekOnceLoaded = null;
    // An edit the platform is part-way through would land on the new
    // sources instead. With this load counted, those waiting do nothing.
    if (_editsPending > 0) {
      await _windowEdits.timeout(_moveTimeout, onTimeout: () {});
      if (token != _loadToken) {
        if (identical(_engineStart, starting)) _engineStart = null;
        _loadFinished();
        return false;
      }
    }
    final load = _player.setAudioSources(
      [for (var i = start; i < end; i++) _child(queue.items[i])],
      initialIndex: queue.index - start,
      initialPosition: initialPosition,
    );
    // Keep the raw future observed: after a timeout we stop awaiting it, and an
    // unobserved rejection would otherwise land in the zone error handler.
    unawaited(load.catchError((Object _) => null));
    try {
      await load.timeout(_loadTimeout);
      if (token != _loadToken) return false;
      // The member edited the queue while this loaded: the window was cut
      // from the queue as it was.
      var synced = queue;
      while (token == _loadToken && !identical(_queue, synced)) {
        final latest = _queue;
        if (latest == null) break;
        synced = latest;
        await _safely(_syncWindow(loading: true));
      }
      if (token != _loadToken) return false;
      final asked = _seekOnceLoaded;
      _seekOnceLoaded = null;
      if (asked != null) await _safely(_player.seek(asked));
      return token == _loadToken;
    } catch (error) {
      if (token != _loadToken || error is PlayerInterruptedException) {
        return false;
      }
      if (report) {
        _setFailure(
          PlaybackFailure(
            sermonId: queue.current.id,
            message: _describe(error),
          ),
        );
      }
      // Drop the native player so the retry starts from a clean instance
      // instead of inheriting a half-prepared one.
      await _release();
      return false;
    } finally {
      if (identical(_engineStart, starting)) _engineStart = null;
      _loadFinished();
    }
  }

  void _loadFinished() {
    _loadsInFlight--;
    if (_loadsInFlight > 0) return;
    if (_movesInFlight == 0) _loadingTo = null;
    // Edits made while a load that has since been replaced was still
    // winding down were left for a load to pick up; none is coming.
    unawaited(_safely(_syncWindow()));
  }

  /// Marks the load bringing the native player up, as the first one after
  /// opening the app does; null when none is.
  ///
  /// just_audio cannot take a second load during that start: the two wait on
  /// each other, and nothing plays again until the app is closed. Opening the
  /// app from a shared link did exactly that, asking for its message while
  /// the last one was being put back, so [_loadSource] calls the start off
  /// first. A load on a player already up replaces the one before it by
  /// itself.
  Object? _engineStart;

  static String _describe(Object error) {
    if (error is TimeoutException) {
      return 'That message took too long to load. Check your connection and '
          'try again.';
    }
    if (error is PlayerException) {
      return 'We couldn\u2019t play that message (error ${error.code}). '
          'Tap retry to try again.';
    }
    return 'We couldn\u2019t play that message. Tap retry to try again.';
  }

  Future<void> _release() async {
    try {
      await _player.stop();
    } catch (_) {
      // Already torn down; nothing left to release.
    }
    _hasWindow = false;
  }

  /// Starts the engine WITHOUT waiting on it: just_audio's `play()` future
  /// completes only when playback pauses, stops or ends, so awaiting it held
  /// every caller (handoff seeks, note anchors, history) hostage until the
  /// member pressed pause.
  ///
  /// The speech session is re-applied first, every time: video_player adds
  /// `.mixWithOthers` to the shared iOS session whenever a Home wall video
  /// initialises, a mixable session is never the Now Playing app (Control
  /// Center and the lock screen showed "Not Playing"), and just_audio's play
  /// only re-activates the session, it never re-applies it.
  ///
  /// Returns false, without starting, when the load behind [token] was
  /// superseded meanwhile.
  Future<bool> _startEngine([int? token]) async {
    await _configureSession();
    if (token != null && token != _loadToken) return false;
    unawaited(
      _player.play().catchError((Object _) {
        // Reported through the playback event stream.
      }),
    );
    return true;
  }

  /// Whether [sermon] is already loaded and healthy, so a new request can
  /// attach to it instead of reloading the source.
  ///
  /// A load still in flight does not count: just_audio drops a seek while
  /// it is loading, so a Next / Previous / `startAt` aimed at it would land
  /// nowhere. Those requests take the fresh-load path instead, which applies
  /// the position as the load's initial position and supersedes the old one.
  bool _isLive(Sermon sermon) =>
      _currentSermon?.id == sermon.id &&
      _failure == null &&
      _hasWindow &&
      _loadsInFlight == 0 &&
      _player.processingState != ProcessingState.idle;

  // ── Playback control ───────────────────────────────────────────────────────

  /// Plays [sermon] as part of [queue] (the list the member launched from;
  /// null plays it alone), from [startAt] when given or else the saved
  /// resume point. [title] names that list.
  ///
  /// What the member added themselves ([PlaybackQueue.yours]) is kept and
  /// still plays next. [yours] names those messages when [queue] already
  /// holds them: a queue handed back from the video engine.
  ///
  /// Re-requesting the message already on air does not reload it: the queue
  /// is adopted, [startAt] is sought, and paused or finished playback
  /// resumes.
  ///
  /// Returns once the source is prepared and the engine has been started,
  /// never waiting for playback itself to end. Never throws: returns true
  /// when playback started, false when it did not (in which case [failure]
  /// describes why, unless a newer request took over).
  Future<bool> play(
    Sermon sermon, {
    Duration? startAt,
    List<Sermon>? queue,
    String? title,
    Set<String> yours = const {},
  }) async {
    final launched = PlaybackQueue.from(sermon, queue, null, title);
    final next = _withPick(
      yours.isNotEmpty
          ? launched.marking(yours)
          : launched.carrying(_queue?.yours ?? const []),
    );
    if (!_isLive(sermon) ||
        (startAt == null &&
            _player.processingState == ProcessingState.completed &&
            _stoppedShort)) {
      return _playFrom(next, startAt: startAt);
    }

    _setInterrupted(false);
    if (queue != null && next != _queue) {
      _queue = next;
      _emitQueue();
      await _safely(_syncWindow());
    }
    if (startAt != null) {
      await _player.seek(startAt);
    } else if (_player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero, index: _player.currentIndex);
    } else {
      await _rewindAfterBreak();
    }
    await _startEngine();
    return true;
  }

  /// Loads [playbackQueue]'s current message and starts it; see [play].
  Future<bool> _playFrom(
    PlaybackQueue playbackQueue, {
    Duration? startAt,
  }) async {
    _setInterrupted(false);
    final sermon = playbackQueue.current;
    final token = ++_loadToken;
    if (_currentSermon?.id == sermon.id) {
      _saveCurrentPosition();
    } else {
      _leaveOnAir();
    }
    _queue = playbackQueue;
    _currentSermon = sermon;
    _recoveredFrom = null;
    _setRecovering(false);
    _setFailure(null);
    _emitQueue();

    if (!sermon.hasAudio) {
      // Nothing to stream. Loading an empty URL wedges the player rather than
      // failing, so refuse it up front.
      // The previous message must not keep playing under this failure.
      if (_hasWindow) await _release();
      _setFailure(
        PlaybackFailure(
          sermonId: sermon.id,
          // Video-only sermons are routed to the video engine before they can
          // reach this service (see startPlayback), so this is a backstop only.
          message: sermon.hasVideo
              ? 'This message has no audio recording.'
              : 'This message has no recording yet.',
        ),
      );
      return false;
    }

    final resume = startAt ?? _history.pickUpPoint(sermon);
    if (!await _loadSource(playbackQueue, token, initialPosition: resume)) {
      return false;
    }
    // The real length is known now: a saved point in the closing seconds
    // means the message was finished, so start it over.
    final duration = _player.duration;
    if (startAt == null &&
        resume != null &&
        duration != null &&
        resume >= duration - PlaybackHistory.endGuard) {
      await _player.seek(Duration.zero);
    }
    if (!await _startEngine(token)) return false;

    // Recorded for this load only, once the source is real, so a failed or
    // superseded load never lands in "Recently played" or the play metric.
    _history.recordPlay(sermon);
    if (Firebase.apps.isNotEmpty) {
      // Fire-and-forget engagement event; never blocks playback.
      unawaited(
        FirebaseAnalytics.instance.logEvent(
          name: 'play_sermon',
          parameters: {
            'sermon_id': sermon.id,
            'title': sermon.title,
            'speaker': sermon.speaker,
          },
        ),
      );
    }
    return true;
  }

  /// Re-attempts the loaded sermon after a failure, in the same queue. False
  /// when there is nothing loaded to retry.
  Future<bool> retry() {
    final queue = _queue;
    if (queue == null) return Future.value(false);
    return _playFrom(queue);
  }

  /// Loads [sermon] paused at its saved resume position, without starting
  /// playback. Used on app launch to restore the minimised player where the
  /// listener left off, with the queue it was playing in when that was
  /// saved around [sermon].
  ///
  /// Yields to a real [play]: a restore that resolves after the member has
  /// tapped a message must not steal the player back, which is what used to
  /// leave the first tap of a session silent.
  Future<void> loadPaused(Sermon sermon) async {
    if (_currentSermon != null || !sermon.hasAudio) return;
    final token = ++_loadToken;
    final queue = _withPick(_savedQueueAround(sermon));
    _currentSermon = sermon;
    _queue = queue;
    _emitQueue();
    // A silent restore: nothing was asked for, so nothing is reported.
    final loaded = await _loadSource(
      queue,
      token,
      initialPosition: _history.resumePoint(sermon),
      report: false,
    );
    if (!loaded && token == _loadToken) {
      _currentSermon = null;
      _queue = null;
      _emitQueue();
    }
  }

  // ── Queue edits ────────────────────────────────────────────────────────────

  /// Puts [sermon] straight after the message playing ("Play next").
  ///
  /// With nothing loaded, [sermon] is loaded paused instead, so the mini
  /// player offers it. Returns false for a message with no audio recording,
  /// which the audio queue cannot hold.
  Future<bool> playNext(Sermon sermon) =>
      _addToQueue(sermon, (queue) => queue.playNext(sermon));

  /// Puts [sermon] after what the member already added ("Add to queue"),
  /// ahead of the rest of the list playing; see [playNext].
  Future<bool> addToQueue(Sermon sermon) =>
      _addToQueue(sermon, (queue) => queue.add(sermon));

  Future<bool> _addToQueue(
    Sermon sermon,
    PlaybackQueue Function(PlaybackQueue queue) edit,
  ) async {
    if (!sermon.hasAudio) return false;
    if (_queue == null) {
      await loadPaused(sermon);
      return _currentSermon?.id == sermon.id;
    }
    await _editQueue(edit);
    return true;
  }

  /// Takes back adding [sermon]: the queue as it was [before], or, when
  /// another message has started since, the queue without [sermon].
  Future<void> undoAdd(Sermon sermon, PlaybackQueue before) =>
      _editQueue((queue) {
        if (queue.current.id == before.current.id) return before;
        final at = queue.items.indexWhere((s) => s.id == sermon.id);
        return at < 0 ? queue : queue.removeAt(at);
      });

  /// Takes the entry at [index] (into [PlaybackQueue.items]) out of the
  /// queue. The message playing cannot be removed. Removing Autoplay's pick
  /// brings up another.
  Future<void> removeFromQueue(int index) => _editQueue((queue) {
    final pick = queue.pick;
    if (pick != null && index == queue.items.length - 1) {
      _declinedPicks.add(pick.id);
    }
    return queue.removeAt(index);
  });

  /// Empties the member's own queue; the rest of the list stays.
  Future<void> clearYours() => _editQueue((queue) => queue.clearYours());

  /// Empties the rest of the list playback was launched from.
  Future<void> clearRest() => _editQueue((queue) => queue.clearRest());

  /// Moves the queue entry at [from] to [to] (indexes into
  /// [PlaybackQueue.items]).
  Future<void> moveInQueue(int from, int to) =>
      _editQueue((queue) => queue.move(from, to));

  Future<void> _editQueue(
    PlaybackQueue Function(PlaybackQueue queue) edit,
  ) async {
    final queue = _queue;
    if (queue == null) return;
    final edited = _withPick(edit(queue));
    if (edited == queue) return;
    _queue = edited;
    _emitQueue();
    // Mid-load the load re-syncs the window itself once it lands.
    if (_loadsInFlight == 0) await _safely(_syncWindow());
  }

  /// [queue] with a message for Autoplay at its end, unless it already has
  /// one, or with none while Autoplay is off.
  PlaybackQueue _withPick(PlaybackQueue queue) {
    if (!_autoplay) return queue.withPick(null);
    if (queue.picked) return queue;
    return queue.withPick(_pickNext?.call(queue, _declinedPicks));
  }

  /// Gives Autoplay its message when there was none to pick from before: the
  /// library has loaded since the player came back at launch.
  Future<void> refreshPick() => _editQueue((queue) => queue);

  /// Moves to the next message in the queue. No-op at the end.
  Future<void> skipToNext() async {
    final queue = _queue;
    if (queue == null || !queue.hasNext) return;
    await _moveTo(queue.index + 1);
  }

  /// Spotify-style Previous: restarts the current message once it is past
  /// [PlaybackQueue.restartThreshold], otherwise steps back one message.
  Future<void> skipToPrevious() async {
    final queue = _queue;
    if (queue == null) return;
    switch (queue.previousAction(position)) {
      case PreviousAction.restart:
        await _moveTo(queue.index, startAt: Duration.zero);
      case PreviousAction.previousItem:
        await _moveTo(queue.index - 1);
      case PreviousAction.none:
        return;
    }
  }

  /// Moves to the queue entry at [index] (into [PlaybackQueue.items]), from
  /// its resume point: a row tapped in the queue sheet. What the member
  /// added is not skipped: it plays after this one. No-op for the message
  /// already playing.
  Future<void> skipToQueueItem(int index) async {
    final queue = _queue;
    if (queue == null || index == queue.index) return;
    final (ready, at) = queue.jumpingTo(index);
    // Not waited for: the queue changes at once, and another tap landing
    // before the window caught up would leave [at] pointing elsewhere.
    unawaited(_editQueue((_) => ready));
    await _moveTo(at);
  }

  /// Goes to the queue entry at [index] and plays it from [startAt], else
  /// from where the member left it.
  ///
  /// The queue moves at once, so the app and the notification answer the tap
  /// and a second quick one counts from the new message; the native player
  /// follows, straight to the last of them.
  Future<void> _moveTo(int index, {Duration? startAt}) async {
    final queue = _queue!;
    if (!_isLive(queue.current)) {
      // Nothing live to move within (failed or released): load the target
      // fresh, keeping the queue.
      await _playFrom(_withPick(queue.moveTo(index)), startAt: startAt);
      return;
    }
    final target = queue.items[index];
    _setInterrupted(false);
    if (index != queue.index) {
      _leaveOnAir();
      _queue = _withPick(queue.moveTo(index));
      _currentSermon = target;
      _lastPositionSave = null;
      _recoveredFrom = null;
      _setFailure(null);
    }
    final at = startAt ?? _history.pickUpPoint(target) ?? Duration.zero;
    final token = _loadToken;
    final move = ++_moveToken;
    bool superseded() => token != _loadToken || move != _moveToken;
    _movesInFlight++;
    _loadingTo = at;
    _emitQueue();
    var landed = false;
    try {
      await _safely(
        _inTurn(() async {
          if (superseded()) return;
          final native = _player.sequence.indexWhere((s) => s.tag == target.id);
          if (native < 0) return;
          await _player.seek(at, index: native);
          // The platform reports the new index after it has answered.
          await _player.currentIndexStream
              .firstWhere((i) => i == native)
              .timeout(_moveTimeout);
          landed = true;
        }),
      );
    } finally {
      _movesInFlight--;
      if (_movesInFlight == 0 && _loadsInFlight == 0) _loadingTo = null;
    }
    if (superseded()) return;
    if (!landed) {
      // Not lined up (a second quick skip), or the seek failed.
      await _playFrom(_queue!, startAt: startAt);
      return;
    }
    _history.recordPlay(target);
    await _startEngine(token);
    await _safely(_syncWindow());
  }

  /// How long a skip waits for the native player to say it moved before the
  /// message is loaded afresh instead.
  static const Duration _moveTimeout = Duration(seconds: 3);

  /// Pauses playback; position is saved via the [playerStateStream] listener.
  ///
  /// A silent recovery in progress is called off: its reload must not start
  /// the message again behind the member's back. The point the stream
  /// stopped at is saved, so Play reloads from there.
  Future<void> pause() async {
    _setInterrupted(false);
    if (_recovering) {
      _loadToken++;
      _setRecovering(false);
    }
    await _player.pause();
  }

  /// Resumes after a [pause], reloading first when there is nothing live to
  /// resume (a failed load, or a native player that was released). A message
  /// that played to the end starts over instead of sitting on its last frame.
  Future<void> resume() async {
    _setInterrupted(false);
    final queue = _queue;
    if (queue == null) return;
    if (_failure != null ||
        !_hasWindow ||
        _player.processingState == ProcessingState.idle ||
        (_player.processingState == ProcessingState.completed &&
            _stoppedShort)) {
      await _playFrom(queue);
      return;
    }
    if (_player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero, index: _player.currentIndex);
    } else {
      await _rewindAfterBreak();
    }
    await _startEngine();
  }

  /// Paused for a while, the message picks up a few seconds before it
  /// stopped, so the member catches the thread again.
  Future<void> _rewindAfterBreak() async {
    final sermon = _onAir;
    if (sermon == null || _player.playing) return;
    final back = _history.rewindAfterBreak(sermon);
    if (back > Duration.zero) await _safely(seekBy(-back));
  }

  /// The phone closed the message (its notification swiped away), not the
  /// member in the app: coming back to the app brings it back, paused, as
  /// opening the app afresh does.
  bool get closedFromPhone => _closedFromPhone;
  bool _closedFromPhone = false;

  /// [stop], from the notification or the phone's Recents. One swipe of
  /// Samsung's media card asks twice (stop, then notification removed); the
  /// second finds nothing left and must not forget the first.
  Future<void> closeFromPhone() async {
    if (_currentSermon == null) return;
    await stop();
    _closedFromPhone = _currentSermon == null;
  }

  /// Stops playback and releases the current audio source and queue.
  ///
  /// Position is captured synchronously before the async stop so it is not
  /// lost if [_currentSermon] is cleared mid-teardown.
  Future<void> stop() async {
    _closedFromPhone = false;
    _loadToken++;
    _saveCurrentPosition();
    _recoveredFrom = null;
    _setRecovering(false);
    _setInterrupted(false);
    _setFailure(null);
    _hasWindow = false;
    try {
      await _player.stop();
    } catch (e) {
      // A native dispose that fails (the player is already released)
      // surfaces from stop(). The engine is stopped either way; never let it
      // escape the caller (an audio-to-video switch).
      debugPrint('AudioPlayerService.stop: $e');
    } finally {
      _currentSermon = null;
      _queue = null;
      _emitQueue();
    }
  }

  Future<void> seek(Duration position) async {
    if (_loadsInFlight > 0) {
      // A seek now would make just_audio forget which message it is loading
      // and where: it opened the wrong one. Applied once the load is ready.
      _loadingTo = position;
      _seekOnceLoaded = position;
      return;
    }
    if (_movesInFlight > 0) {
      // Behind the skip, or it would move the message being left.
      _loadingTo = position;
      return _safely(_inTurn(() => _player.seek(position)));
    }
    // Moved while paused: that is where the member wants to pick up, so Play
    // does not go back from it ([_rewindAfterBreak]).
    final sermon = _onAir;
    if (sermon != null &&
        !_player.playing &&
        _player.processingState != ProcessingState.completed) {
      _history.savePosition(sermon, position);
    }
    return _player.seek(position);
  }

  /// Moves the playhead by [offset] within the message ([TimeSkip]). The
  /// in-app skip buttons and the notification / lock-screen rewind and
  /// fast-forward all land here.
  Future<void> seekBy(Duration offset) => seek(
    TimeSkip.target(
      position,
      offset,
      duration ?? _currentSermon?.duration,
    ),
  );

  /// Sets and persists the playback rate.
  Future<void> setSpeed(double speed) {
    _cache.cachePreference(speedPreferenceKey, speed);
    return _player.setSpeed(speed);
  }

  /// Turns Autoplay on or off and persists it. Off takes its message off the
  /// end of the queue; what the member queued or launched still plays.
  Future<void> setAutoplay(bool enabled) async {
    _cache.cachePreference(autoplayPreferenceKey, enabled);
    if (_autoplay == enabled) return;
    _autoplay = enabled;
    if (!_autoplayController.isClosed) _autoplayController.add(enabled);
    await _editQueue((queue) => queue);
  }

  /// Set by the sleep timer's "End of this message": the engine stops at the
  /// end of the message playing whatever is queued. Not persisted.
  bool _stopAtEnd = false;

  /// Whether the next message is lined up in the native window, so the
  /// engine rolls on to it by itself.
  bool get _linesUpNext => !_stopAtEnd;

  /// Makes the engine stop at the end of the message playing ([hold]), or
  /// lets it roll on through the queue again. For the sleep timer.
  Future<void> stopAtEndOfMessage(bool hold) async {
    if (_stopAtEnd == hold) return;
    _stopAtEnd = hold;
    await _lineUpChanged();
  }

  /// Lines the next message up, or takes it out of the native window, after
  /// [_linesUpNext] changed. The message on air is never touched.
  Future<void> _lineUpChanged() async {
    if (_linesUpNext) {
      await _safely(_syncWindow());
      return;
    }
    await _safely(
      _inTurn(() async {
        if (_loadsInFlight > 0 || !_hasWindow) return;
        final nativeIndex = _player.currentIndex;
        if (nativeIndex == null) return;
        final length = _player.audioSources.length;
        if (nativeIndex + 1 < length) {
          await _player.removeAudioSourceRange(nativeIndex + 1, length);
        }
      }),
    );
  }

  /// The playback volume, 0 to 1. Only the sleep timer's fade changes it.
  double get volume => _player.volume;

  Future<void> setVolume(double volume) =>
      _safely(_player.setVolume(volume.clamp(0.0, 1.0)));

  /// Repeats the current message when it ends (lock screen included).
  Future<void> setRepeatOne(bool enabled) =>
      _player.setLoopMode(enabled ? LoopMode.one : LoopMode.off);

  // ── Lifecycle ──────────────────────────────────────────────────────────────

  Future<void> dispose() async {
    _stallTimer?.cancel();
    // Flush position before tearing down subscriptions.
    if (_player.playing) _saveCurrentPosition();
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    _networkLock.hold(false);
    await _recoveringController.close();
    await _interruptedController.close();
    await _autoplayController.close();
    await _failureController.close();
    await _queueController.close();
    await _player.dispose();
  }
}
