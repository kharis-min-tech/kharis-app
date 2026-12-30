import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import 'package:kharis_app/core/utils/media_url.dart';
import 'package:kharis_app/features/player/data/audio_player_service.dart';
import 'package:kharis_app/features/player/data/media_button_link.dart';
import 'package:kharis_app/features/player/data/time_skip.dart';
import 'package:kharis_app/shared/models/sermon.dart';

/// The OS media controls (Android's media notification, the iOS lock screen
/// and Control Center, CarPlay, headset buttons) bound to the app's
/// [AudioPlayerService].
///
/// Mirrors the service onto [playbackState], [mediaItem] and [queue], and
/// routes every control into the same service methods the in-app buttons
/// call. `AudioService.init` creates the one instance in `main`, before any
/// player exists; the service [attach]es itself once the app creates it.
/// Tests construct it directly, without the platform.
class KharisAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  /// [brandArtwork] is the artwork shown for messages without any.
  ///
  /// [restoreButtons] reconnects the phone's buttons to this handler; called
  /// whenever a message loads or starts playing.
  KharisAudioHandler({
    this.brandArtwork,
    this.restoreButtons = MediaButtonLink.restore,
  });

  /// See [MediaButtonLink].
  final Future<void> Function() restoreButtons;

  /// The app's square brand artwork (the launcher dove on brand violet).
  static const String brandArtworkAsset = 'assets/icon/icon.png';

  /// Edge of the brand artwork copy: plenty for the notification and lock
  /// screen, without parcelling a 1024-px bitmap to the system.
  static const int _brandArtworkSize = 512;

  /// `file://` URI of the brand artwork the OS shows for a message without
  /// usable artwork of its own, instead of a blank tile. Null when it could
  /// not be written (web), leaving the OS's own placeholder.
  final Uri? brandArtwork;

  /// Skip back [TimeSkip.back]. The interval the OS shows comes from
  /// `AudioServiceConfig.rewindInterval`.
  static const MediaControl skipBack = MediaControl(
    androidIcon: 'drawable/audio_service_fast_rewind',
    label: 'Back 15 seconds',
    action: MediaAction.rewind,
  );

  /// Skip forward [TimeSkip.forward] (`fastForwardInterval`).
  static const MediaControl skipForward = MediaControl(
    androidIcon: 'drawable/audio_service_fast_forward',
    label: 'Forward 15 seconds',
    action: MediaAction.fastForward,
  );

  /// Previous and Next as Android sees them: custom buttons rather than its
  /// own skip actions.
  ///
  /// Since Android 13 the system lays media buttons out itself. Its own
  /// Previous and Next take the places beside Play, and with either one
  /// missing the next custom button moves in, so -15 and +15 changed places
  /// with the message's position in its list. As custom buttons, placed in
  /// the order given, -15 and +15 always sit beside Play with these outside
  /// them. Headset and Bluetooth keys do not depend on the buttons: they
  /// arrive through [click].
  static const MediaControl previousMessage = MediaControl(
    androidIcon: 'drawable/audio_service_skip_previous',
    label: 'Previous message',
    action: MediaAction.custom,
    customAction: CustomMediaAction(name: _previousName),
  );

  /// See [previousMessage].
  static const MediaControl nextMessage = MediaControl(
    androidIcon: 'drawable/audio_service_skip_next',
    label: 'Next message',
    action: MediaAction.custom,
    customAction: CustomMediaAction(name: _nextName),
  );

  static const String _previousName = 'kharis.previous';
  static const String _nextName = 'kharis.next';

  /// Registers the app's one handler with the OS. Call once, before any
  /// player is created. The intervals are what the iOS lock screen and
  /// Control Center label their skip buttons with.
  static Future<KharisAudioHandler> init() async {
    final brand = await _writeBrandArtwork();
    return AudioService.init(
      builder: () => KharisAudioHandler(brandArtwork: brand),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.kharis.church.channel.audio',
        androidNotificationChannelName: 'Kharis audio playback',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
        rewindInterval: TimeSkip.back,
        fastForwardInterval: TimeSkip.forward,
      ),
    );
  }

  /// Copies [brandArtworkAsset] into the app support directory as a PNG, once
  /// (an existing copy is reused), so media items can point the OS at a file.
  /// Bundled bytes only, never the network.
  static Future<Uri?> _writeBrandArtwork() async {
    if (kIsWeb) return null;
    try {
      final directory = await getApplicationSupportDirectory();
      final file = File('${directory.path}/now_playing_artwork.png');
      if (!await file.exists()) {
        final asset = await rootBundle.load(brandArtworkAsset);
        final codec = await ui.instantiateImageCodec(
          asset.buffer.asUint8List(asset.offsetInBytes, asset.lengthInBytes),
          targetWidth: _brandArtworkSize,
          targetHeight: _brandArtworkSize,
        );
        final frame = await codec.getNextFrame();
        final png = await frame.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        frame.image.dispose();
        codec.dispose();
        if (png == null) return null;
        await file.writeAsBytes(
          png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
          flush: true,
        );
      }
      return file.uri;
    } catch (_) {
      // No writable support directory: the OS shows its own placeholder.
      return null;
    }
  }

  AudioPlayerService? _service;
  final List<StreamSubscription<Object?>> _subscriptions = [];

  /// The queue last published to [queue], so it is rebuilt only when the
  /// member starts from another list.
  List<Sermon>? _publishedItems;

  /// Binds the OS controls to [service], replacing any earlier binding.
  void attach(AudioPlayerService service) {
    _unbind();
    _service = service;
    void refresh(Object? _) => _broadcast();
    _subscriptions.addAll([
      service.playbackEventStream.listen(refresh, onError: _ignore),
      service.playerStateStream.listen(refresh, onError: _ignore),
      service.queueStream.listen(refresh),
      service.failureStream.listen(refresh),
      service.recoveringStream.listen(refresh),
      service.interruptedStream.listen(refresh),
      service.durationStream.listen(refresh, onError: _ignore),
      service.speedStream.listen(refresh, onError: _ignore),
    ]);
    _broadcast();
  }

  /// Unbinds [service] (it is being disposed) and clears the OS controls.
  void detach(AudioPlayerService service) {
    if (!identical(_service, service)) return;
    _unbind();
    _broadcast();
  }

  void _unbind() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    _service = null;
  }

  static void _ignore(Object _) {}

  // ── Service -> OS ──────────────────────────────────────────────────────────

  void _broadcast() {
    final service = _service;
    final sermon = service?.currentSermon;
    if (service == null || sermon == null) {
      // Idle takes the notification down and releases Now Playing.
      _publishedItems = null;
      if (queue.value.isNotEmpty) queue.add(const []);
      if (mediaItem.value != null) mediaItem.add(null);
      playbackState.add(PlaybackState());
      return;
    }

    final items = service.queue?.items;
    if (!identical(items, _publishedItems)) {
      _publishedItems = items;
      queue.add([for (final s in items ?? const <Sermon>[]) itemFor(s)]);
    }
    final item = itemFor(sermon, duration: service.duration);
    final shown = mediaItem.value;
    final next = _stateOf(service);
    if (shown?.id != item.id ||
        (next.playing && !playbackState.value.playing)) {
      unawaited(restoreButtons());
    }
    // MediaItem equality is by id only; a length learned later must still
    // reach the seek bar.
    if (shown == null ||
        shown.id != item.id ||
        shown.duration != item.duration) {
      mediaItem.add(item);
    }
    playbackState.add(next);
  }

  /// [sermon] as the OS shows it: title, speaker as artist, series as album,
  /// artwork (the [brandArtwork] when it has none usable) and length
  /// ([duration] when the catalogue has none).
  MediaItem itemFor(Sermon sermon, {Duration? duration}) {
    final art = usableMediaUrl(sermon.artworkUrl);
    return MediaItem(
      id: sermon.id,
      title: sermon.title,
      artist: sermon.speaker,
      album: sermon.series ?? 'Kharis Church',
      artUri: art != null ? Uri.parse(art) : brandArtwork,
      duration: sermon.duration ?? duration,
    );
  }

  static PlaybackState _stateOf(AudioPlayerService service) {
    final playbackQueue = service.queue;
    final hasPrevious = playbackQueue?.hasPrevious ?? false;
    final hasNext = playbackQueue?.hasNext ?? false;
    final failed = service.failure != null;
    final engine = service.processingState;
    // Playback that will come back by itself: a dropped stream the service
    // is reloading silently, (Android) ExoPlayer just idled on an error
    // while just_audio still says playing and the service has yet to react,
    // or a call / another app's short sound holding the message
    // ([AudioPlayerService.interrupted]). All read as buffering, never
    // paused: audio_service demotes the foreground service and drops its
    // wake lock on a paused edge, and Android 12+ refuses to promote it
    // again from the background, so playback then died with the screen
    // locked.
    final reconnecting =
        !failed &&
        (service.recovering ||
            service.interrupted ||
            (service.playing && engine == ProcessingState.idle));
    // As the in-app button: a failed, finished or released engine offers
    // Play, whatever just_audio's playing flag says.
    final playing =
        reconnecting ||
        (service.playing &&
            !failed &&
            engine != ProcessingState.completed &&
            engine != ProcessingState.idle);
    final playPause = playing ? MediaControl.pause : MediaControl.play;
    // Android fills its places in this order: beside Play, then outside.
    // Previous stays at the first message, where it starts it again, so
    // nothing takes its place; Next is last and can go without moving any.
    final android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final first = !android && hasPrevious ? 1 : 0;
    return PlaybackState(
      controls: android
          ? [
              skipBack,
              playPause,
              skipForward,
              previousMessage,
              if (hasNext) nextMessage,
            ]
          : [
              if (hasPrevious) MediaControl.skipToPrevious,
              skipBack,
              playPause,
              skipForward,
              if (hasNext) MediaControl.skipToNext,
            ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
        MediaAction.stop,
      },
      androidCompactActionIndices: [first, first + 1, first + 2],
      processingState: reconnecting
          ? AudioProcessingState.buffering
          : _processingOf(engine, failed: failed),
      playing: playing,
      updatePosition: service.position,
      bufferedPosition: service.bufferedPosition,
      speed: service.speed,
      queueIndex: playbackQueue?.index,
    );
  }

  /// A message is loaded whenever this is asked, so the engine idling (a
  /// failed load released it, or a failed stream stopped it) reads as ready
  /// and paused: the notification keeps the message with Play, which
  /// retries. Idle would take the notification down.
  static AudioProcessingState _processingOf(
    ProcessingState engine, {
    required bool failed,
  }) {
    if (failed) return AudioProcessingState.ready;
    return switch (engine) {
      ProcessingState.idle => AudioProcessingState.ready,
      ProcessingState.loading => AudioProcessingState.loading,
      ProcessingState.buffering => AudioProcessingState.buffering,
      ProcessingState.ready => AudioProcessingState.ready,
      ProcessingState.completed => AudioProcessingState.completed,
    };
  }

  // ── OS -> service ──────────────────────────────────────────────────────────

  @override
  Future<void> play() async => _service?.resume();

  @override
  Future<void> pause() async => _service?.pause();

  @override
  Future<void> seek(Duration position) async => _service?.seek(position);

  @override
  Future<void> rewind() async => _service?.seekBy(-TimeSkip.back);

  @override
  Future<void> fastForward() async => _service?.seekBy(TimeSkip.forward);

  @override
  Future<void> skipToNext() async => _service?.skipToNext();

  @override
  Future<void> skipToPrevious() async => _service?.skipToPrevious();

  /// The Android buttons [previousMessage] and [nextMessage].
  @override
  Future<dynamic> customAction(
    String name, [
    Map<String, dynamic>? extras,
  ]) async {
    switch (name) {
      case _previousName:
        await skipToPrevious();
      case _nextName:
        await skipToNext();
      default:
        return super.customAction(name, extras);
    }
  }

  /// A tap on a queue entry (Android Auto, CarPlay): plays it in the same
  /// queue, as a tap in Up next does.
  @override
  Future<void> skipToQueueItem(int index) async {
    final service = _service;
    final playbackQueue = service?.queue;
    if (service == null || playbackQueue == null) return;
    if (index < 0 || index >= playbackQueue.items.length) return;
    if (index == playbackQueue.index) return;
    await service.play(playbackQueue.items[index], queue: playbackQueue.items);
  }

  /// How soon after a stop the notification must go for the two to be one
  /// swipe. On a Galaxy S21 they came a tenth of a second apart.
  static const Duration _swipeWindow = Duration(seconds: 2);

  /// When [stop] last paused a playing message.
  DateTime? _stoppedAt;

  /// Stop from the phone, a headset or a car. A message that is playing only
  /// pauses, keeping its place, its queue and its notification, so it is
  /// still there to carry on. One already paused is closed.
  @override
  Future<void> stop() async {
    if (!playbackState.value.playing) return _close();
    _stoppedAt = DateTime.now();
    await pause();
  }

  /// Android: the notification was removed.
  ///
  /// Samsung shows one media card, and swiping it away (another app's, say)
  /// tells every player to stop and removes every player's notification, the
  /// one playing out of sight too (seen on a Galaxy S21, Dec 2026). So a
  /// message still playing, or stopped only a moment ago, carries on, and its
  /// notification comes back. Swiped away once paused, the message closes.
  @override
  Future<void> onNotificationDeleted() async {
    final stoppedAt = _stoppedAt;
    _stoppedAt = null;
    if (playbackState.value.playing) {
      // Publishing the message again posts its notification again.
      mediaItem.add(mediaItem.value);
    } else if (stoppedAt != null &&
        DateTime.now().difference(stoppedAt) < _swipeWindow) {
      await play();
    } else {
      await _close();
    }
  }

  Future<void> _close() async {
    await _service?.closeFromPhone();
    await super.stop();
  }

  /// Android: the app was swiped away from Recents, which means "close it".
  /// The message stops with its place saved. Left playing, the service kept
  /// the whole app alive behind it, and opening the app again only showed
  /// what was there before. (iOS ends the app itself.)
  @override
  Future<void> onTaskRemoved() => _close();
}
