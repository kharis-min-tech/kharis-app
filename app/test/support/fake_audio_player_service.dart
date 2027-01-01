import 'dart:async';

import 'package:just_audio/just_audio.dart';

import 'package:kharis_app/features/player/data/audio_player_service.dart';
import 'package:kharis_app/features/player/data/time_skip.dart';
import 'package:kharis_app/shared/models/sermon.dart';

/// One [FakeAudioPlayerService.play] request, as the caller made it.
class PlayCall {
  const PlayCall(
    this.sermon, {
    this.startAt,
    this.queue,
    this.title,
    this.yours = const {},
  });

  final Sermon sermon;
  final Duration? startAt;
  final List<Sermon>? queue;
  final String? title;
  final Set<String> yours;
}

/// [AudioPlayerService] with no just_audio engine behind it.
///
/// Shared by every widget test that needs the player: it records what the UI
/// drives it to do and keeps a real [PlaybackQueue], so Previous / Next obey
/// the production rules. Extend it to override a single behaviour.
class FakeAudioPlayerService implements AudioPlayerService {
  final List<PlayCall> calls = [];
  final List<Duration> seekCalls = [];
  final List<double> speedCalls = [];
  int stopCalls = 0;
  int pauseCalls = 0;
  int resumeCalls = 0;
  int nextCalls = 0;
  int previousCalls = 0;
  bool resumed = false;

  /// What [play] reports; set false to simulate a failed load.
  bool playResult = true;

  /// When set, [play] does not return until this completes: a slow load.
  Future<void>? playGate;

  /// Live position reported to callers ([position]).
  Duration positionValue = Duration.zero;

  Sermon? current;
  PlaybackQueue? _queue;
  double _speed = 1.0;
  bool _repeatOne = false;

  final StreamController<Duration> positions =
      StreamController<Duration>.broadcast();
  final StreamController<PlayerState> playerStates =
      StreamController<PlayerState>.broadcast();
  final StreamController<Duration?> durations =
      StreamController<Duration?>.broadcast();
  final StreamController<PlaybackQueue?> _queueController =
      StreamController<PlaybackQueue?>.broadcast();

  /// The sermons [play] was asked for, in order.
  List<Sermon> get playCalls => [for (final call in calls) call.sermon];

  @override
  Sermon? get currentSermon => current;

  @override
  Duration get position => positionValue;

  @override
  PlaybackQueue? get queue => _queue;

  @override
  Stream<PlaybackQueue?> get queueStream => _queueController.stream;

  @override
  bool closedFromPhone = false;

  @override
  Future<void> closeFromPhone() async {
    await stop();
    closedFromPhone = true;
  }

  /// What the saved queue is on; see [AudioPlayerService.savedMessage].
  Sermon? saved;

  @override
  Sermon? get savedMessage => saved;

  @override
  PlaybackFailure? get failure => null;

  @override
  Stream<PlaybackFailure?> get failureStream => const Stream.empty();

  @override
  bool get recovering => false;

  @override
  Stream<bool> get recoveringStream => const Stream.empty();

  @override
  bool get interrupted => false;

  @override
  Stream<bool> get interruptedStream => const Stream.empty();

  @override
  Stream<PlayerState> get playerStateStream => playerStates.stream;

  @override
  Stream<Duration> get positionStream => positions.stream;

  @override
  Stream<Duration?> get durationStream => durations.stream;

  @override
  Stream<PlaybackEvent> get playbackEventStream => const Stream.empty();

  @override
  bool get playing => false;

  @override
  ProcessingState get processingState => ProcessingState.idle;

  @override
  Duration get bufferedPosition => Duration.zero;

  @override
  Duration? get duration => current?.duration;

  @override
  double get speed => _speed;

  @override
  Stream<double> get speedStream => const Stream.empty();

  @override
  bool get repeatOne => _repeatOne;

  @override
  Stream<bool> get repeatOneStream => _repeatController.stream;

  final StreamController<bool> _repeatController =
      StreamController<bool>.broadcast();

  void _setQueue(PlaybackQueue? queue) {
    _queue = queue;
    _queueController.add(queue);
  }

  @override
  Future<bool> play(
    Sermon sermon, {
    Duration? startAt,
    List<Sermon>? queue,
    String? title,
    Set<String> yours = const {},
  }) async {
    calls.add(
      PlayCall(
        sermon,
        startAt: startAt,
        queue: queue,
        title: title,
        yours: yours,
      ),
    );
    if (!playResult) return false;
    current = sermon;
    final launched = PlaybackQueue.from(sermon, queue, null, title);
    _setQueue(
      yours.isNotEmpty
          ? launched.marking(yours)
          : launched.carrying(_queue?.yours ?? const []),
    );
    if (startAt != null) positionValue = startAt;
    final gate = playGate;
    if (gate != null) await gate;
    return true;
  }

  @override
  Future<bool> retry() async => false;

  @override
  Future<void> loadPaused(Sermon sermon) async {}

  Future<bool> _addToQueue(
    Sermon sermon,
    PlaybackQueue Function(PlaybackQueue queue) edit,
  ) async {
    if (!sermon.hasAudio) return false;
    final queue = _queue;
    if (queue == null) {
      current = sermon;
      _setQueue(PlaybackQueue.from(sermon));
    } else {
      _setQueue(edit(queue));
    }
    return true;
  }

  /// The sleep timer's hold at the end of the message, and its fade.
  bool stoppingAtEnd = false;
  double _volume = 1.0;

  @override
  Future<void> stopAtEndOfMessage(bool hold) async => stoppingAtEnd = hold;

  @override
  double get volume => _volume;

  @override
  Future<void> setVolume(double volume) async => _volume = volume;

  bool _autoplay = true;
  final List<bool> autoplayCalls = [];

  @override
  bool get autoplay => _autoplay;

  final StreamController<bool> _autoplayController =
      StreamController<bool>.broadcast();

  @override
  Stream<bool> get autoplayStream => _autoplayController.stream;

  @override
  Future<void> setAutoplay(bool enabled) async {
    autoplayCalls.add(enabled);
    _autoplay = enabled;
    _autoplayController.add(enabled);
  }

  @override
  List<Object?> get nativeWindow => [
    for (final s in _queue?.items ?? const <Sermon>[]) s.id,
  ];

  @override
  Future<bool> playNext(Sermon sermon) =>
      _addToQueue(sermon, (queue) => queue.playNext(sermon));

  @override
  Future<bool> addToQueue(Sermon sermon) =>
      _addToQueue(sermon, (queue) => queue.add(sermon));

  @override
  Future<void> removeFromQueue(int index) async {
    final queue = _queue;
    if (queue != null) _setQueue(queue.removeAt(index));
  }

  @override
  Future<void> clearYours() async {
    final queue = _queue;
    if (queue != null) _setQueue(queue.clearYours());
  }

  @override
  Future<void> clearRest() async {
    final queue = _queue;
    if (queue != null) _setQueue(queue.clearRest());
  }

  @override
  Future<void> undoAdd(Sermon sermon, PlaybackQueue before) async =>
      _setQueue(before);

  @override
  Future<void> refreshPick() async {}

  /// Gives the queue Autoplay's [sermon], as the engine does by itself.
  void pick(Sermon sermon) => _setQueue(_queue!.withPick(sermon));

  @override
  Future<void> moveInQueue(int from, int to) async {
    final queue = _queue;
    if (queue != null) _setQueue(queue.move(from, to));
  }

  @override
  Future<void> skipToNext() async {
    nextCalls++;
    final queue = _queue;
    if (queue == null || !queue.hasNext) return;
    _setQueue(queue.moveTo(queue.index + 1));
    current = _queue!.current;
    positionValue = Duration.zero;
  }

  /// Every [skipToQueueItem] request, in order.
  final List<int> queueItemSkips = [];

  @override
  Future<void> skipToQueueItem(int index) async {
    queueItemSkips.add(index);
    final queue = _queue;
    if (queue == null || index == queue.index) return;
    final (ready, at) = queue.jumpingTo(index);
    _setQueue(ready.moveTo(at));
    current = _queue!.current;
    positionValue = Duration.zero;
  }

  @override
  Future<void> skipToPrevious() async {
    previousCalls++;
    final queue = _queue;
    if (queue == null) return;
    switch (queue.previousAction(positionValue)) {
      case PreviousAction.restart:
        positionValue = Duration.zero;
        seekCalls.add(Duration.zero);
      case PreviousAction.previousItem:
        _setQueue(queue.moveTo(queue.index - 1));
        current = _queue!.current;
        positionValue = Duration.zero;
      case PreviousAction.none:
        return;
    }
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
  }

  @override
  Future<void> resume() async {
    resumeCalls++;
    resumed = true;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    current = null;
    _setQueue(null);
  }

  @override
  Future<void> seek(Duration position) async {
    seekCalls.add(position);
    positionValue = position;
  }

  @override
  Future<void> seekBy(Duration offset) =>
      seek(TimeSkip.target(positionValue, offset, duration));

  @override
  Future<void> setSpeed(double speed) async {
    speedCalls.add(speed);
    _speed = speed;
  }

  @override
  Future<void> setRepeatOne(bool enabled) async {
    _repeatOne = enabled;
    _repeatController.add(enabled);
  }

  @override
  Future<void> dispose() async {}
}
