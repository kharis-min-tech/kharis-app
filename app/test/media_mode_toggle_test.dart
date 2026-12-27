import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kharis_app/features/player/presentation/media_mode.dart';
import 'package:kharis_app/features/player/presentation/widgets/media_mode_toggle.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/theme/kharis_theme.dart';

Sermon _sermon({String audioUrl = '', String? videoId}) => Sermon(
  id: 's1',
  title: 'Walking in Faith',
  speaker: 'Pastor A',
  audioUrl: audioUrl,
  videoId: videoId,
);

Widget _host(
  Sermon sermon,
  MediaMode active,
  ValueChanged<MediaMode> onSelect,
) {
  return MaterialApp(
    theme: KharisTheme.light(),
    home: Scaffold(
      body: MediaModeToggle(
        sermon: sermon,
        activeMode: active,
        onSelect: onSelect,
      ),
    ),
  );
}

void main() {
  testWidgets('listening to a message with a video: Watch switches to video', (
    tester,
  ) async {
    final sermon = _sermon(audioUrl: 'https://a/x.mp3', videoId: 'abc123');
    MediaMode? selected;
    await tester.pumpWidget(
      _host(sermon, MediaMode.audio, (m) => selected = m),
    );

    expect(find.text('Listen'), findsNothing);
    await tester.tap(find.text('Watch'));
    expect(selected, MediaMode.video);
    expect(find.bySemanticsLabel('Watch the video'), findsOneWidget);
  });

  testWidgets('watching a message with audio: Listen switches to audio', (
    tester,
  ) async {
    final sermon = _sermon(audioUrl: 'https://a/x.mp3', videoId: 'abc123');
    MediaMode? selected;
    await tester.pumpWidget(
      _host(sermon, MediaMode.video, (m) => selected = m),
    );

    expect(find.text('Watch'), findsNothing);
    await tester.tap(find.text('Listen'));
    expect(selected, MediaMode.audio);
    expect(find.bySemanticsLabel('Listen to the audio'), findsOneWidget);
  });

  testWidgets('audio only: nothing to switch to, so nothing shows', (
    tester,
  ) async {
    final sermon = _sermon(audioUrl: 'https://a/x.mp3');
    await tester.pumpWidget(_host(sermon, MediaMode.audio, (_) {}));

    expect(find.text('Watch'), findsNothing);
    expect(find.text('Listen'), findsNothing);
  });

  testWidgets('video only: nothing to switch to, so nothing shows', (
    tester,
  ) async {
    final sermon = _sermon(videoId: 'abc123');
    await tester.pumpWidget(_host(sermon, MediaMode.video, (_) {}));

    expect(find.text('Watch'), findsNothing);
    expect(find.text('Listen'), findsNothing);
  });
}
