import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/features/player/data/kharis_audio_handler.dart';

/// Release builds shrink resources, and audio_service looks its notification
/// icons up by name, so an icon not named in `res/raw/keep.xml` is stripped.
/// Without it every playback state update threw on Android: no media
/// notification, no foreground service, and the app frozen in the background.
void main() {
  final keepFile = File('android/app/src/main/res/raw/keep.xml');

  /// The `tools:keep` patterns, e.g. `@drawable/audio_service_*`.
  List<RegExp> keptPatterns() {
    final xml = keepFile.readAsStringSync();
    final attribute = RegExp(r'tools:keep="([^"]*)"').firstMatch(xml);
    if (attribute == null) return const [];
    return [
      for (final raw in attribute.group(1)!.split(','))
        RegExp(
          '^${RegExp.escape(raw.trim()).replaceAll(r'\*', '.*')}\$',
        ),
    ];
  }

  bool kept(String resource) {
    final reference = '@$resource';
    return keptPatterns().any((pattern) => pattern.hasMatch(reference));
  }

  test('keep.xml exists so release builds keep the notification icons', () {
    expect(keepFile.existsSync(), isTrue);
  });

  test('every control the notification can show keeps its icon', () {
    final controls = <MediaControl>[
      KharisAudioHandler.skipBack,
      KharisAudioHandler.skipForward,
      MediaControl.play,
      MediaControl.pause,
      MediaControl.skipToPrevious,
      MediaControl.skipToNext,
      MediaControl.stop,
    ];
    for (final control in controls) {
      expect(
        kept(control.androidIcon),
        isTrue,
        reason: '${control.androidIcon} (${control.label}) would be stripped',
      );
    }
  });
}
