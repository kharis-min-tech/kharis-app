import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import 'package:kharis_app/features/player/data/playback_history.dart';
import 'package:kharis_app/features/player/presentation/message_video_engine.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/sound_focus_provider.dart';

import 'support/fake_audio_player_service.dart';
import 'support/fake_cache_service.dart';

/// Where a message starts inside its service video comes from the `t=` of a
/// hand-pasted YouTube link. "Getting Christmas Right" carried t=2986s
/// (49:46) for a 47-minute message in a 65-minute video, so Watch opened
/// near the end of the service.
void main() {
  late StreamController<YoutubePlayerValue> values;
  late MessageVideoEngine engine;

  Sermon message({required Duration videoStart}) => Sermon(
    id: '109032',
    title: 'Getting Christmas Right',
    speaker: 'David Antwi',
    audioUrl: 'https://cdn.example/106772.mp3',
    videoId: 'XAPRojtjsn8',
    duration: const Duration(seconds: 2817),
    videoStart: videoStart,
  );

  YoutubePlayerValue loaded(Duration videoLength) => YoutubePlayerValue(
    playerState: PlayerState.playing,
    metaData: YoutubeMetaData(duration: videoLength),
  );

  const videoLength = Duration(minutes: 65, seconds: 14);

  setUp(() {
    values = StreamController<YoutubePlayerValue>.broadcast();
    MessageVideoEngine.debugDisabled = true;
    MessageVideoEngine.debugValues = values.stream;
    engine = MessageVideoEngine(
      history: PlaybackHistory(FakeCacheService()),
      audio: FakeAudioPlayerService(),
      soundFocus: SoundFocus(),
      audioTwinOf: (sermon) => null,
    );
  });

  tearDown(() async {
    engine.dispose();
    await values.close();
    MessageVideoEngine.debugDisabled = false;
    MessageVideoEngine.debugValues = null;
  });

  test('a start time the message cannot fit after is pulled back to the '
      'latest one it fits, at the same point in the message', () async {
    final sermon = message(videoStart: const Duration(seconds: 2986));
    // Listening at 0:04, then Watch.
    engine.start(
      sermon,
      startAt: engine.offsetFor(sermon) + const Duration(seconds: 4),
    );

    values.add(loaded(videoLength));
    await Future<void>.delayed(Duration.zero);

    const latest = Duration(seconds: 65 * 60 + 14 - 2817);
    expect(engine.offset, latest);
    expect(engine.position, latest + const Duration(seconds: 4));
    expect(engine.audioPosition, const Duration(seconds: 4));
  });

  test('a start time that fits is left alone', () async {
    final sermon = message(videoStart: const Duration(minutes: 12));
    engine.start(sermon, startAt: const Duration(minutes: 12, seconds: 4));

    values.add(loaded(videoLength));
    await Future<void>.delayed(Duration.zero);

    expect(engine.offset, const Duration(minutes: 12));
    expect(engine.position, const Duration(minutes: 12, seconds: 4));
  });
}
