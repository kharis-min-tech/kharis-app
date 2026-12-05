import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import 'package:kharis_app/shared/providers/moments_provider.dart';

/// Whether Moments previews and moves on by itself. Off in tests: there is
/// no WebView there, and a preview that never stops keeps the tree from
/// settling. The preview's own test turns it back on.
bool debugMomentsAutoPreview = true;

/// Turns YouTube's captions off in [controller]'s player. The `cc_load_policy`
/// parameter only sets the default, so a video with automatic captions (most
/// Shorts) shows them anyway; unloading the captions module hides them. Call
/// it each time a video starts, since YouTube loads the module per video.
void hideYoutubeCaptions(YoutubePlayerController controller) => unawaited(
  controller.webViewController
      .runJavaScript(
        "try { player.unloadModule('captions'); player.unloadModule('cc'); }"
        ' catch (e) {}',
      )
      .catchError((Object _) {}),
);

/// One muted, control-less YouTube player that the Moments carousel moves
/// from short to short, instead of a player per tile.
///
/// It is made when the app opens: the YouTube player page loads then, and
/// the first short is buffered and held on its first frame, so the first
/// preview starts without a wait.
class MomentPreviewPlayer {
  MomentPreviewPlayer()
    : controller = YoutubePlayerController(
        params: const YoutubePlayerParams(
          mute: true,
          showControls: false,
          showFullscreenButton: false,
          enableCaption: false,
          showVideoAnnotations: false,
          strictRelatedVideos: true,
          playsInline: true,
          // Taps go to the tile under it, which opens the full player.
          pointerEvents: PointerEvents.none,
        ),
      ) {
    _values = controller.stream.listen(_onValue);
    // The YoutubePlayer widget would load the page when first built; loading
    // it now is the point of preloading. The tile shows the WebView itself.
    // ignore: invalid_use_of_internal_member
    unawaited(controller.init());
  }

  final YoutubePlayerController controller;

  /// The short whose moving pictures are on screen now; null while one
  /// loads or the preview is stopped. Until then the tile shows the still.
  final ValueNotifier<String?> showing = ValueNotifier(null);

  /// Whether the preview plays with sound. Muted until the member turns it
  /// on; it then stays on from short to short until [stop].
  final ValueNotifier<bool> soundOn = ValueNotifier(false);

  /// YouTube flashes its own play / pause icon for about half a second
  /// whenever a video starts or stops; the still stays up until it has gone.
  static const Duration _iconFlash = Duration(milliseconds: 700);

  late final StreamSubscription<YoutubePlayerValue> _values;
  Timer? _reveal;
  String? _wanted;
  String? _loaded;
  bool _priming = false;

  /// Buffers [videoId] and holds it paused, ready for [show].
  void prime(String videoId) {
    if (_loaded != null) return;
    _loaded = videoId;
    _priming = true;
    unawaited(controller.loadVideoById(videoId: videoId));
  }

  /// Plays [videoId], muted, from the start of what is buffered.
  void show(String videoId) {
    _wanted = videoId;
    _priming = false;
    if (_loaded == videoId) {
      unawaited(controller.playVideo());
    } else {
      _loaded = videoId;
      showing.value = null;
      unawaited(controller.loadVideoById(videoId: videoId));
    }
  }

  /// Turns the preview's sound on or off.
  void setSound({required bool on}) {
    soundOn.value = on;
    unawaited(on ? controller.unMute() : controller.mute());
  }

  /// Pauses the preview and mutes it again; the tile goes back to the
  /// still.
  void stop() {
    _wanted = null;
    _priming = false;
    _reveal?.cancel();
    showing.value = null;
    if (soundOn.value) setSound(on: false);
    unawaited(controller.pauseVideo());
  }

  void _onValue(YoutubePlayerValue value) {
    final playing = value.playerState == PlayerState.playing;
    if (playing) hideYoutubeCaptions(controller);
    if (_priming && playing) {
      _priming = false;
      unawaited(controller.pauseVideo());
      return;
    }
    final wanted = _wanted;
    if (!playing || wanted == null || value.metaData.videoId != wanted) {
      _reveal?.cancel();
      showing.value = null;
      return;
    }
    if (showing.value == wanted || (_reveal?.isActive ?? false)) return;
    _reveal = Timer(_iconFlash, () {
      if (_wanted == wanted) showing.value = wanted;
    });
  }

  void dispose() {
    _reveal?.cancel();
    unawaited(_values.cancel());
    showing.dispose();
    soundOn.dispose();
    unawaited(controller.close());
  }
}

/// The app's [MomentPreviewPlayer], primed with the newest short as soon as
/// Moments load. Null on the web, where the tile previews the still alone,
/// and in tests.
final momentPreviewPlayerProvider = Provider<MomentPreviewPlayer?>((ref) {
  if (kIsWeb || !debugMomentsAutoPreview) return null;
  final player = MomentPreviewPlayer();
  ref.onDispose(player.dispose);
  ref.listen(momentsProvider, (_, next) {
    final moments = next.valueOrNull;
    if (moments != null && moments.isNotEmpty) {
      player.prime(moments.first.videoId);
    }
  }, fireImmediately: true);
  return player;
});
