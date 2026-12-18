import 'package:flutter_test/flutter_test.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import 'package:kharis_app/features/player/presentation/widgets/video_transport.dart';

/// Watch spent its first seconds showing Play over the artwork while YouTube
/// loaded, so it looked paused.
void main() {
  test('a loading video shows the spinner, not Play', () {
    expect(videoLoading(PlayerState.unknown), isTrue);
    expect(videoLoading(PlayerState.unStarted), isTrue);
    expect(videoLoading(PlayerState.buffering), isTrue);
  });

  test('a playing, paused, ended or cued video does not', () {
    for (final state in [
      PlayerState.playing,
      PlayerState.paused,
      PlayerState.ended,
      PlayerState.cued,
    ]) {
      expect(videoLoading(state), isFalse, reason: '$state');
    }
  });
}
