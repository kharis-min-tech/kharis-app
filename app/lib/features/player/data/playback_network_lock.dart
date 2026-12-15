import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Keeps the Wi-Fi radio awake while a message streams with the screen off.
///
/// ExoPlayer only does this when asked (`setWakeMode(WAKE_MODE_NETWORK)`),
/// and just_audio never asks, so with the screen locked Wi-Fi could drop into
/// power save mid-message. The stream then ran dry a buffer later (about 50
/// seconds) and playback failed. `MainActivity` holds a Wi-Fi lock on
/// [channelName] while [hold] is true.
///
/// Every call is best-effort: no channel (iOS, web, tests) is a no-op.
class PlaybackNetworkLock {
  PlaybackNetworkLock(this._set);

  /// The platform lock on Android; a no-op elsewhere.
  factory PlaybackNetworkLock.platform() {
    if (kIsWeb || !Platform.isAndroid) return PlaybackNetworkLock.none();
    const channel = MethodChannel(channelName);
    return PlaybackNetworkLock(
      (held) => channel.invokeMethod<void>('setWifiLock', {'held': held}),
    );
  }

  /// Does nothing (platforms without the lock, tests).
  factory PlaybackNetworkLock.none() => PlaybackNetworkLock((_) async {});

  static const String channelName = 'com.kharis.church/playback_locks';

  final Future<void> Function(bool held) _set;
  bool? _held;

  /// Whether the lock is held, as last asked.
  bool get held => _held ?? false;

  /// Holds or releases the lock. Repeats of the current state are dropped.
  void hold(bool held) {
    if (_held == held) return;
    _held = held;
    unawaited(
      _set(held).catchError((Object _) {
        // No handler (activity gone, older build): playback goes on without
        // the lock, as it did before.
      }),
    );
  }
}
