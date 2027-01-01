import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';

/// A just_audio platform with no native engine, so the REAL
/// `AudioPlayerService` (and just_audio's own `AudioPlayer`) can run in a
/// test. Behaves like the native players where it matters:
///
/// - `play()` completes only when playback pauses, stops or completes — the
///   exact behaviour that made `await _player.play()` block its callers;
/// - `seek(index:)`, concatenating inserts and removals move `currentIndex`
///   the way ExoPlayer / AVQueuePlayer do.
///
/// Positions do not advance on their own; tests [FakeAudioPlatformPlayer.seek]
/// or call [FakeAudioPlatformPlayer.complete].
class FakeJustAudioPlatform extends JustAudioPlatform {
  FakeAudioPlatformPlayer? player;

  /// When set, the next load stays in [ProcessingStateMessage.loading] until
  /// this completes: a slow network. Consumed by that one load.
  Future<void>? holdNextLoad;

  /// When set, the native player is not up until this completes: a cold
  /// start. Consumed by the one player.
  Future<void>? holdInit;

  /// A native player that is already released: the disposePlayer call fails
  /// and the player has no dispose() fallback, so just_audio surfaces an
  /// UnimplementedError from stop().
  bool failDispose = false;

  /// When set, the next load fails the way a dead connection does. Consumed
  /// by that one load.
  bool failNextLoad = false;

  /// Every load across every native player: just_audio creates a new one
  /// after a release, and [FakeAudioPlatformPlayer.loads] only has its own.
  final List<LoadRequest> allLoads = [];

  /// Installs the fake platform and silences the audio_session channel.
  static FakeJustAudioPlatform install() {
    final platform = FakeJustAudioPlatform();
    JustAudioPlatform.instance = platform;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.ryanheise.audio_session'),
          (_) async => null,
        );
    return platform;
  }

  @override
  Future<AudioPlayerPlatform> init(InitRequest request) async {
    final hold = holdInit;
    holdInit = null;
    if (hold != null) await hold;
    final created = FakeAudioPlatformPlayer(request.id, this);
    player = created;
    return created;
  }

  @override
  Future<DisposePlayerResponse> disposePlayer(
    DisposePlayerRequest request,
  ) async {
    if (failDispose) {
      throw PlatformException(code: 'dispose', message: 'already released');
    }
    await player?.dispose(DisposeRequest());
    return DisposePlayerResponse();
  }

  @override
  Future<DisposeAllPlayersResponse> disposeAllPlayers(
    DisposeAllPlayersRequest request,
  ) async {
    return DisposeAllPlayersResponse();
  }
}

class FakeAudioPlatformPlayer extends AudioPlayerPlatform {
  FakeAudioPlatformPlayer(super.id, [this._platform]);

  final FakeJustAudioPlatform? _platform;

  /// Bumped per load, so a held load that a newer one replaced resolves
  /// without touching the newer load's state (as the native players do).
  int _loadSerial = 0;

  /// Length every loaded item reports.
  static const Duration itemDuration = Duration(minutes: 30);

  final _events = StreamController<PlaybackEventMessage>.broadcast();

  ProcessingStateMessage _state = ProcessingStateMessage.idle;
  Duration _position = Duration.zero;
  int? _index;
  int _length = 0;
  bool _playing = false;
  Completer<void>? _playCompleter;

  /// Every load request, in order.
  final List<LoadRequest> loads = [];

  /// Every seek request, in order.
  final List<SeekRequest> seeks = [];

  bool get playing => _playing;
  int? get index => _index;
  int get length => _length;
  Duration get position => _position;
  LoopModeMessage loopMode = LoopModeMessage.off;
  double speed = 1.0;

  /// Set while the native player reports an error (just_audio 0.10 carries
  /// errors as fields on the playback event, not as stream errors).
  int? _errorCode;
  String? _errorMessage;

  void _broadcast() {
    _events.add(
      PlaybackEventMessage(
        processingState: _state,
        updatePosition: _position,
        updateTime: DateTime.now(),
        bufferedPosition: _position,
        icyMetadata: null,
        duration: _state == ProcessingStateMessage.idle ? null : itemDuration,
        currentIndex: _index,
        androidAudioSessionId: null,
        errorCode: _errorCode,
        errorMessage: _errorMessage,
      ),
    );
  }

  /// Plays the current item to its end (no auto-advance), or to [at] when
  /// its stream was cut short.
  void complete({Duration at = itemDuration}) {
    _position = at;
    _state = ProcessingStateMessage.completed;
    _broadcast();
    _playCompleter?.complete();
    _playCompleter = null;
  }

  /// The stream drops mid-playback: the native player reports an error on
  /// its playback event, as a lost connection does. [idle] is Android's
  /// fatal error: ExoPlayer drops to idle (just_audio still says playing).
  /// [code] 10000000 is just_audio's "Connection aborted" interruption.
  void failStream({int code = 2001, bool idle = false}) {
    _errorCode = code;
    _errorMessage = 'Source error: connection reset';
    if (idle) _state = ProcessingStateMessage.idle;
    _broadcast();
  }

  /// The native player recovers on its own (rebuffers and carries on).
  void recover() {
    _errorCode = null;
    _errorMessage = null;
    _state = ProcessingStateMessage.buffering;
    _broadcast();
    _state = ProcessingStateMessage.ready;
    _broadcast();
  }

  /// The stream stops delivering mid-playback: the native player sits
  /// buffering with playback on, and (as just_audio on iOS) says nothing else.
  void stall() {
    _state = ProcessingStateMessage.buffering;
    _broadcast();
  }

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => _events.stream;

  @override
  Future<LoadResponse> load(LoadRequest request) async {
    final serial = ++_loadSerial;
    loads.add(request);
    _platform?.allLoads.add(request);
    final source = request.audioSourceMessage;
    // A fresh load starts clean, as the native players do.
    _errorCode = null;
    _errorMessage = null;
    // ...and, until it is ready, reports the start (seen on device: a
    // reloaded stream read 0:00 before it reached its point).
    _position = Duration.zero;
    _length = source is ConcatenatingAudioSourceMessage
        ? source.children.length
        : 1;
    _state = ProcessingStateMessage.loading;
    _broadcast();
    final hold = _platform?.holdNextLoad;
    _platform?.holdNextLoad = null;
    if (hold != null) await hold;
    await Future<void>.delayed(Duration.zero);
    if (_platform?.failNextLoad ?? false) {
      _platform!.failNextLoad = false;
      _state = ProcessingStateMessage.idle;
      _broadcast();
      throw PlatformException(code: '2001', message: 'connection reset');
    }
    if (serial != _loadSerial) return LoadResponse(duration: itemDuration);
    _index = request.initialIndex ?? 0;
    _position = request.initialPosition ?? Duration.zero;
    _state = ProcessingStateMessage.ready;
    _broadcast();
    return LoadResponse(duration: itemDuration);
  }

  @override
  Future<PlayResponse> play(PlayRequest request) async {
    if (_playing) return PlayResponse();
    _playing = true;
    _broadcast();
    final completer = _playCompleter = Completer<void>();
    await completer.future;
    return PlayResponse();
  }

  @override
  Future<PauseResponse> pause(PauseRequest request) async {
    _playing = false;
    _broadcast();
    _playCompleter?.complete();
    _playCompleter = null;
    return PauseResponse();
  }

  @override
  Future<SeekResponse> seek(SeekRequest request) async {
    seeks.add(request);
    _position = request.position ?? Duration.zero;
    if (request.index != null) _index = request.index;
    if (_state == ProcessingStateMessage.completed) {
      _state = ProcessingStateMessage.ready;
    }
    _broadcast();
    return SeekResponse();
  }

  @override
  Future<ConcatenatingInsertAllResponse> concatenatingInsertAll(
    ConcatenatingInsertAllRequest request,
  ) async {
    final count = request.children.length;
    final current = _index;
    if (current != null && request.index <= current) _index = current + count;
    _length += count;
    _broadcast();
    return ConcatenatingInsertAllResponse();
  }

  @override
  Future<ConcatenatingRemoveRangeResponse> concatenatingRemoveRange(
    ConcatenatingRemoveRangeRequest request,
  ) async {
    final count = request.endIndex - request.startIndex;
    final current = _index;
    if (current != null && request.endIndex <= current) {
      _index = current - count;
    }
    _length -= count;
    _broadcast();
    return ConcatenatingRemoveRangeResponse();
  }

  @override
  Future<ConcatenatingMoveResponse> concatenatingMove(
    ConcatenatingMoveRequest request,
  ) async => ConcatenatingMoveResponse();

  @override
  Future<DisposeResponse> dispose(DisposeRequest request) async {
    if (_platform?.failDispose ?? false) {
      throw UnimplementedError('dispose() has not been implemented.');
    }
    _playing = false;
    _state = ProcessingStateMessage.idle;
    _playCompleter?.complete();
    _playCompleter = null;
    _broadcast();
    return DisposeResponse();
  }

  /// The last volume set, and every one in order (the sleep timer's fade).
  double volume = 1.0;
  final List<double> volumes = [];

  @override
  Future<SetVolumeResponse> setVolume(SetVolumeRequest request) async {
    volume = request.volume;
    volumes.add(request.volume);
    return SetVolumeResponse();
  }

  @override
  Future<SetSpeedResponse> setSpeed(SetSpeedRequest request) async {
    speed = request.speed;
    return SetSpeedResponse();
  }

  @override
  Future<SetPitchResponse> setPitch(SetPitchRequest request) async =>
      SetPitchResponse();

  @override
  Future<SetSkipSilenceResponse> setSkipSilence(
    SetSkipSilenceRequest request,
  ) async => SetSkipSilenceResponse();

  @override
  Future<SetLoopModeResponse> setLoopMode(SetLoopModeRequest request) async {
    loopMode = request.loopMode;
    return SetLoopModeResponse();
  }

  @override
  Future<SetShuffleModeResponse> setShuffleMode(
    SetShuffleModeRequest request,
  ) async => SetShuffleModeResponse();

  @override
  Future<SetShuffleOrderResponse> setShuffleOrder(
    SetShuffleOrderRequest request,
  ) async => SetShuffleOrderResponse();

  @override
  Future<SetAutomaticallyWaitsToMinimizeStallingResponse>
  setAutomaticallyWaitsToMinimizeStalling(
    SetAutomaticallyWaitsToMinimizeStallingRequest request,
  ) async => SetAutomaticallyWaitsToMinimizeStallingResponse();

  @override
  Future<SetCanUseNetworkResourcesForLiveStreamingWhilePausedResponse>
  setCanUseNetworkResourcesForLiveStreamingWhilePaused(
    SetCanUseNetworkResourcesForLiveStreamingWhilePausedRequest request,
  ) async => SetCanUseNetworkResourcesForLiveStreamingWhilePausedResponse();

  @override
  Future<SetPreferredPeakBitRateResponse> setPreferredPeakBitRate(
    SetPreferredPeakBitRateRequest request,
  ) async => SetPreferredPeakBitRateResponse();

  @override
  Future<SetAllowsExternalPlaybackResponse> setAllowsExternalPlayback(
    SetAllowsExternalPlaybackRequest request,
  ) async => SetAllowsExternalPlaybackResponse();

  @override
  Future<SetAndroidAudioAttributesResponse> setAndroidAudioAttributes(
    SetAndroidAudioAttributesRequest request,
  ) async => SetAndroidAudioAttributesResponse();
}
