import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Reconnects the phone's media buttons to the app (Android).
///
/// Closed and opened again quickly, audio_service starts a new service
/// without its link back to the app: the media card shows the message, but
/// its buttons do nothing (seen on a Galaxy S21, Dec 2026). `MainActivity`
/// answers on [channelName]; see `MediaButtonLink.java`.
abstract final class MediaButtonLink {
  static const String channelName = 'com.kharis.church/media_buttons';

  /// Safe to call at any time, as often as needed; never throws.
  static Future<void> restore() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await const MethodChannel(channelName).invokeMethod<bool>('restore');
    } catch (_) {
      // No handler: the buttons stay as audio_service left them.
    }
  }
}
