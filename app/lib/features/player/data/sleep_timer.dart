import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart' show PlayerState, ProcessingState;

import 'package:kharis_app/features/player/data/audio_player_service.dart';

/// What the sleep timer is set to: off, the end of this message, or a
/// countdown of listening time.
@immutable
class SleepTimerState {
  const SleepTimerState.off()
    : endOfMessage = false,
      remaining = null,
      length = null;
  const SleepTimerState.endOfMessage()
    : endOfMessage = true,
      remaining = null,
      length = null;
  const SleepTimerState.countdown(Duration this.remaining, {this.length})
    : endOfMessage = false;

  /// Stopping when the message playing ends.
  final bool endOfMessage;

  /// Listening time left on a countdown; null otherwise.
  final Duration? remaining;

  /// The countdown that was set ([SleepTimer.presets]); null otherwise.
  final Duration? length;

  bool get isOn => endOfMessage || remaining != null;

  @override
  bool operator ==(Object other) =>
      other is SleepTimerState &&
      other.endOfMessage == endOfMessage &&
      other.remaining == remaining &&
      other.length == length;

  @override
  int get hashCode => Object.hash(endOfMessage, remaining, length);
}

/// The player's sleep timer.
///
/// Its job is to stop a member who falls asleep listening from losing their
/// place, having the message marked finished, or autoplaying all night:
///
/// - "End of this message" holds the engine at the end of the message
///   playing ([AudioPlayerService.stopAtEndOfMessage]), whatever Autoplay
///   says, and pauses there.
/// - A countdown (15, 30, 45 or 60 minutes) counts listening time only, so
///   a pause stops the clock. Its last [fade] fades the volume out; then the
///   message goes back to where the fade began and pauses, so the saved
///   place is where the member last heard it at full volume.
///
/// Setting the timer again, or turning it off, restores the volume.
class SleepTimer {
  SleepTimer(
    this._audio, {
    this.tick = const Duration(seconds: 1),
    this.fade = const Duration(seconds: 15),
  });

  final AudioPlayerService _audio;

  /// How often a countdown is advanced.
  final Duration tick;

  /// How long the volume takes to fade out at the end of a countdown.
  final Duration fade;

  /// The countdown choices the player offers, after "End of this message".
  static const List<Duration> presets = [
    Duration(minutes: 15),
    Duration(minutes: 30),
    Duration(minutes: 45),
    Duration(minutes: 60),
  ];

  /// The timer's setting, and a countdown's time left as it runs.
  final ValueNotifier<SleepTimerState> state = ValueNotifier(
    const SleepTimerState.off(),
  );

  Timer? _ticker;
  StreamSubscription<PlayerState>? _states;

  /// Whether this timer holds the engine at the end of the message, and the
  /// wait for the member to play again that lets the hold go.
  bool _holding = false;
  StreamSubscription<PlayerState>? _release;

  /// Where the fade began, once a countdown reaches its last [fade].
  Duration? _fadeFrom;

  /// Stops when the message playing ends.
  Future<void> endOfMessage() async {
    await _clear();
    state.value = const SleepTimerState.endOfMessage();
    _holding = true;
    await _audio.stopAtEndOfMessage(true);
    _states = _audio.playerStateStream.listen((playerState) {
      if (playerState.processingState != ProcessingState.completed) return;
      unawaited(_endedHeld());
    });
  }

  /// Stops after [length] of listening.
  Future<void> start(Duration length) async {
    await _clear();
    state.value = SleepTimerState.countdown(length, length: length);
    _ticker = Timer.periodic(tick, (_) => unawaited(_onTick()));
  }

  /// Turns the timer off.
  Future<void> cancel() async {
    await _clear();
    state.value = const SleepTimerState.off();
  }

  Future<void> dispose() async {
    await _clear();
    state.dispose();
  }

  Future<void> _onTick() async {
    final remaining = state.value.remaining;
    // Listening time only: a paused message keeps its time.
    if (remaining == null || !_audio.playing) return;
    final left = remaining - tick;
    if (left <= Duration.zero) {
      await _finishCountdown();
      return;
    }
    state.value = SleepTimerState.countdown(left, length: state.value.length);
    if (left <= fade) {
      _fadeFrom ??= _audio.position;
      await _audio.setVolume(left.inMilliseconds / fade.inMilliseconds);
    }
  }

  Future<void> _finishCountdown() async {
    _ticker?.cancel();
    _ticker = null;
    final from = _fadeFrom;
    _fadeFrom = null;
    // Back to where the fade began, then pause: the pause saves this point
    // as the place to pick up from.
    if (from != null) await _audio.seek(from);
    await _audio.pause();
    await _audio.setVolume(1);
    state.value = const SleepTimerState.off();
  }

  /// The held message ended: pause there (it is finished, and nothing more
  /// plays). The hold is let go once the member plays again, not now: lining
  /// the next message up behind an ended one could start it.
  Future<void> _endedHeld() async {
    await _states?.cancel();
    _states = null;
    await _audio.pause();
    state.value = const SleepTimerState.off();
    _release = _audio.playerStateStream.listen((playerState) {
      if (playerState.playing) unawaited(_letGo());
    });
  }

  /// Lets the engine roll on again as Autoplay says.
  Future<void> _letGo() async {
    await _release?.cancel();
    _release = null;
    if (!_holding) return;
    _holding = false;
    await _audio.stopAtEndOfMessage(false);
  }

  Future<void> _clear() async {
    _ticker?.cancel();
    _ticker = null;
    await _states?.cancel();
    _states = null;
    if (_fadeFrom != null || _audio.volume < 1) await _audio.setVolume(1);
    _fadeFrom = null;
    await _letGo();
  }
}
