import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import 'package:kharis_app/features/friends/providers/friends_providers.dart';
import 'package:kharis_app/features/notes/data/note_timeline_key.dart';
import 'package:kharis_app/features/notes/data/notepad.dart' show noteMoments;
import 'package:kharis_app/features/notes/presentation/widgets/sermon_notes_sheet.dart'
    show NoteTimelineBinding;
import 'package:kharis_app/features/player/data/audio_player_service.dart';
import 'package:kharis_app/features/player/data/first_hints.dart';
import 'package:kharis_app/features/player/data/playback_history.dart';
import 'package:kharis_app/features/player/presentation/media_mode.dart';
import 'package:kharis_app/features/player/presentation/message_video_engine.dart';
import 'package:kharis_app/features/player/presentation/player_explore.dart';
import 'package:kharis_app/features/player/presentation/playback_launcher.dart'
    show seriesQueue, startAudioPlayback;
import 'package:kharis_app/features/player/presentation/widgets/media_mode_toggle.dart';
import 'package:kharis_app/features/player/presentation/widgets/compact_player_bar.dart';
import 'package:kharis_app/features/player/presentation/widgets/playback_error_banner.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_actions.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_discovery.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_controls.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_header.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_top_bar.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_video_surface.dart';
import 'package:kharis_app/features/player/presentation/widgets/seek_bar.dart';
import 'package:kharis_app/features/player/presentation/widgets/video_error_banner.dart';
import 'package:kharis_app/features/player/presentation/widgets/video_transport.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/notes_provider.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/shared/providers/sound_focus_provider.dart';
import 'package:kharis_app/ui/components/components.dart';
import 'package:kharis_app/ui/components/k_layout.dart' show kClear;

export 'package:kharis_app/features/player/presentation/media_mode.dart';

/// Whether [a] and [b] are variants of the same physical message (API mp3,
/// `yt_` CMS doc, bare feed entry), which share one timeline.
bool _sameMessage(Sermon a, Sermon b) =>
    a.id == b.id ||
    NoteTimelineKey.of(a).canonical == NoteTimelineKey.of(b).canonical;

/// Unified media player: one screen for every message, whatever media it
/// carries. An Audio | Video segmented toggle switches engines in place,
/// handing the playback position across so the timeline never resets:
///
/// - Audio drives [AudioPlayerService] (just_audio) — mini-player, lock-screen
///   and CarPlay semantics are untouched.
/// - Video drives a [YoutubePlayerController]; while it owns playback the
///   audio source is fully stopped (not just paused) so the engines never
///   double-play or fight over the audio session.
/// - Switching back to audio disposes the YouTube controller outright — no
///   idle iframe keeps rendering behind an audio session — and the screen is
///   kept awake only while video is actually rolling.
///
/// Both engines save their position into one shared resume point
/// ([PlaybackHistory]), so a handoff is exact even when the other engine was
/// not the last one playing. That point lives on the AUDIO timeline: an API
/// sermon's video is the whole service and its mp3 starts [Sermon.videoStart]
/// into it, so every position crossing into or out of the video engine is
/// shifted by that offset. Previous / Next walk [queue] in both modes; in
/// audio mode the screen follows the audio engine as it moves through it.
class MediaPlayerScreen extends ConsumerStatefulWidget {
  const MediaPlayerScreen({
    super.key,
    required this.sermon,
    this.mode,
    this.queue,
    this.queueTitle,
    this.startAt,
  });

  final Sermon sermon;

  /// The medium to open. Null derives it from the sermon via
  /// [resolveInitialMode]; audio wins when both media exist.
  final MediaMode? mode;

  /// The list playback was launched from. Null uses the audio engine's
  /// current queue (opened from the mini player).
  final List<Sermon>? queue;

  /// What [queue] is called ("The Portraits Of Christ"), for the queue sheet.
  final String? queueTitle;

  /// Where to open, on the AUDIO timeline (a shared link's `t`). Wins over
  /// the live and saved positions; null keeps the usual resume behaviour.
  final Duration? startAt;

  /// A video that has not started after this long gets the error banner.
  static const Duration videoStartTimeout = MessageVideoEngine.startTimeout;

  /// A video that played, then sits buffering this long, gets the banner.
  static const Duration videoStallTimeout = MessageVideoEngine.stallTimeout;

  /// See [MessageVideoEngine.debugDisabled].
  @visibleForTesting
  static bool get debugDisableVideoEngine => MessageVideoEngine.debugDisabled;
  @visibleForTesting
  static set debugDisableVideoEngine(bool value) =>
      MessageVideoEngine.debugDisabled = value;

  /// See [MessageVideoEngine.debugNoteBinding].
  @visibleForTesting
  static NoteTimelineBinding? get debugVideoNoteBinding =>
      MessageVideoEngine.debugNoteBinding;
  @visibleForTesting
  static set debugVideoNoteBinding(NoteTimelineBinding? value) =>
      MessageVideoEngine.debugNoteBinding = value;

  /// See [MessageVideoEngine.debugValues].
  @visibleForTesting
  static Stream<YoutubePlayerValue>? get debugVideoValues =>
      MessageVideoEngine.debugValues;
  @visibleForTesting
  static set debugVideoValues(Stream<YoutubePlayerValue>? value) =>
      MessageVideoEngine.debugValues = value;

  /// See [MessageVideoEngine.debugLastStart].
  @visibleForTesting
  static Duration? get debugLastVideoStart => MessageVideoEngine.debugLastStart;
  @visibleForTesting
  static set debugLastVideoStart(Duration? value) =>
      MessageVideoEngine.debugLastStart = value;

  /// The note pins most recently handed to the video seek bar (video
  /// timeline). The bar itself needs a live YouTube bridge, which
  /// [debugDisableVideoEngine] skips, so tests read the mapping here.
  @visibleForTesting
  static List<Duration>? debugLastVideoPins;

  @override
  ConsumerState<MediaPlayerScreen> createState() => _MediaPlayerScreenState();
}

class _MediaPlayerScreenState extends ConsumerState<MediaPlayerScreen> {
  late MediaMode _mode;

  /// The message on screen. Starts as [MediaPlayerScreen.sermon]; changes
  /// when the member skips, or the audio engine advances on its own.
  late Sermon _sermon;

  /// What Previous / Next walk while video owns playback (the audio engine,
  /// which holds the queue in audio mode, is stopped then).
  List<Sermon> _queueItems = const [];

  /// The name of the list [_queueItems] came from, and which of them the
  /// member queued themselves: handed back to the audio engine with them.
  String? _queueTitle;
  Set<String> _yours = const {};

  late final PlaybackHistory _history;
  late final AudioPlayerService _audio;

  /// The video engine; it holds no embed while audio owns playback.
  late final MessageVideoEngine _video;

  /// Backgrounding: a playing video hands off to its audio recording (the
  /// WebView embed may not play in the background), or, with none, the
  /// member is told why it paused once they are back.
  late final AppLifecycleListener _lifecycle;
  bool _owesBackgroundNote = false;
  bool _switching = false;

  final ScrollController _scroll = ScrollController();

  /// The audio transport and the scroll viewport, to tell when the
  /// transport has scrolled out of view ([_compact]).
  final _transportKey = GlobalKey();
  final _viewportKey = GlobalKey();

  /// The transport is out of view: the compact bar shows at the top.
  bool _compact = false;

  void _onPlayerScroll() {
    final transport =
        _transportKey.currentContext?.findRenderObject() as RenderBox?;
    final viewport =
        _viewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (transport == null || viewport == null || !transport.attached) return;
    final bottom = transport.localToGlobal(Offset(0, transport.size.height)).dy;
    final top = viewport.localToGlobal(Offset.zero).dy;
    final compact = bottom < top;
    if (compact != _compact) setState(() => _compact = compact);
  }

  @override
  void initState() {
    super.initState();
    _history = ref.read(playbackHistoryProvider);
    _audio = ref.read(audioPlayerServiceProvider);
    _video = MessageVideoEngine(
      history: _history,
      audio: _audio,
      soundFocus: ref.read(soundFocusProvider.notifier),
      audioTwinOf: _audioTwinOf,
    );
    _sermon = widget.sermon;
    _scroll.addListener(_onPlayerScroll);
    // onHide, not onInactive: Control Center and the notification shade
    // only make the app inactive, and must not cut the video.
    _lifecycle = AppLifecycleListener(
      onHide: _onAppHidden,
      onShow: _onAppShown,
    );
    _mode = resolveInitialMode(widget.sermon, widget.mode);
    final live = _audio.queue;
    if (widget.queue == null && live != null) {
      _adopt(live);
    } else {
      _queueItems = widget.queue ?? const <Sermon>[];
      _queueTitle = widget.queueTitle;
    }
    if (_mode == MediaMode.video) {
      // The stop below clears the engine's queue; what the member queued
      // themselves still plays next.
      if (widget.queue != null) _queueFor(_sermon, live?.yours ?? const []);
      final startAt = widget.startAt;
      final handoff = startAt != null
          ? startAt + _video.offsetFor(_sermon)
          : _audioHandoff();
      // Video owns playback now: release the audio source and session
      // entirely so nothing competes in the background. The stop saves the
      // resume position, so the message picks up cleanly if audio returns.
      unawaited(_audio.stop());
      _video.start(_sermon, startAt: handoff);
    } else if (widget.startAt != null) {
      // play() seeks in place when this message is already on air.
      unawaited(
        startAudioPlayback(
          ref,
          _sermon,
          startAt: widget.startAt,
          queue: _queueItems,
          title: _queueTitle,
          yours: _yours,
        ),
      );
    } else {
      _attachOrStartAudio();
    }
    _video.addListener(_onVideoChanged);
    if (_sermon.hasTranscript) {
      final hints = ref.read(firstHintsProvider);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) hints.offer(FirstHint.transcript);
      });
    }
  }

  /// The engine's embed, error or web start moved: redraw.
  void _onVideoChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    // Audio deliberately keeps playing on close — the mini player takes over.
    _video.removeListener(_onVideoChanged);
    if (_mode == MediaMode.video) _video.savePosition();
    _video.dispose();
    _scroll.dispose();
    _lifecycle.dispose();
    super.dispose();
  }

  // ── Engine management ──────────────────────────────────────────────────────

  /// The saved shared resume point (audio timeline) for [sermon]. Read
  /// through the audio recording so the end guard compares against the
  /// audio length, not a whole-service video's.
  Duration _savedAudioPoint(Sermon sermon) =>
      _history.resumePoint(_audioTwinOf(sermon) ?? sermon) ?? Duration.zero;

  /// Every moment marked in this message's notes as seek-bar pins — each
  /// `[m:ss]` stamp in its notepad, and the position of any older
  /// one-note-per-moment note — on the timeline of the engine on screen.
  /// Notes live on the AUDIO timeline (one per message), so video mode shifts
  /// them by the same offset the handoff and the notes binding use. Watching
  /// the notes keeps the pins live as the notepad saves.
  /// Friends' notes on this message, on the timeline of the engine on
  /// screen (shifted for video like [_notePins]).
  List<SeekBarFriendNote> _friendNotes() {
    final isVideo = _mode == MediaMode.video;
    return [
      for (final (friend, note) in ref.watch(
        friendMessageNotesProvider(NoteTimelineKey.of(_sermon).canonical),
      ))
        SeekBarFriendNote(
          at: isVideo ? _video.toVideo(note.at) : note.at,
          name: friend.firstName,
          text: note.text,
        ),
    ];
  }

  List<Duration> _notePins() {
    final notes = ref.watch(sermonNotesProvider(NoteTimelineKey.of(_sermon)));
    final isVideo = _mode == MediaMode.video;
    return [
      for (final note in notes)
        for (final moment in noteMoments(note))
          isVideo ? _video.toVideo(moment) : moment,
    ];
  }

  /// Where video should start (video timeline): the live audio position when
  /// audio is on this message, else the shared saved resume point — shifted
  /// to where the message sits in the video. A fresh start therefore opens
  /// at the message itself in a full-service video.
  Duration _audioHandoff() {
    final offset = _video.offsetFor(_sermon);
    final playing = _audio.currentSermon;
    if (playing != null && _sameMessage(playing, _sermon)) {
      final live = _audio.position;
      if (live > Duration.zero) return live + offset;
    }
    return _savedAudioPoint(_sermon) + offset;
  }

  /// Starts audio, unless the service already holds this message healthy —
  /// opened from the mini player, or pushed right after [startPlayback] kicked
  /// the load off — in which case the screen just attaches to it.
  void _attachOrStartAudio() {
    if (_audio.currentSermon?.id == _sermon.id && _audio.failure == null) {
      return;
    }
    _startAudio(_sermon);
  }

  /// Starts [sermon] on the audio engine in the queue held here.
  void _startAudio(Sermon sermon, {Duration? startAt}) => unawaited(
    startAudioPlayback(
      ref,
      sermon,
      startAt: startAt,
      queue: _queueItems,
      title: _queueTitle,
      yours: _yours,
    ),
  );

  /// Switches engines in place, handing the playback position across
  /// (mapped through [Sermon.videoStart], see [MediaPlayerScreen]).
  Future<void> _switchMode(MediaMode target) async {
    if (target == _mode || _switching) return;
    if (target == MediaMode.video) {
      if (!_sermon.hasVideo) return;
      final handoff = _audioHandoff();
      // Full stop, not pause: the video session must not fight a live
      // audio source. The stop also saves the shared resume point.
      unawaited(_audio.stop());
      _video.start(_sermon, startAt: handoff);
      setState(() => _mode = MediaMode.video);
      return;
    }

    final twin = _audioTwin();
    if (twin == null) return;
    // Held only across the position query: the audio load below can take up
    // to its timeout, and a Video tap meanwhile must still switch back.
    _switching = true;
    final Duration handoff;
    try {
      handoff = await _video.handoffPosition() ?? _savedAudioPoint(_sermon);
    } finally {
      _switching = false;
    }
    if (!mounted || _mode != MediaMode.video) return;
    _handOffToAudio(twin, handoff);
  }

  /// Video -> audio at [handoff] (audio timeline): saves the shared point,
  /// releases the video engine and starts [twin] there.
  void _handOffToAudio(Sermon twin, Duration handoff) {
    _history.savePosition(_sermon, handoff);
    // Stop, don't pause: an iframe kept alive under an audio session is
    // exactly the battery drain this screen exists to avoid.
    _video.stop();
    _adoptIntoQueue(twin);
    setState(() {
      _sermon = twin;
      _mode = MediaMode.audio;
    });
    // The engine seeks at load time, so the member hears the handoff
    // point straight away instead of a blip from the old resume point.
    _startAudio(twin, startAt: handoff > Duration.zero ? handoff : null);
  }

  /// The app left the screen (home, app switcher, lock): a playing video
  /// carries on as its audio recording from the same point, so the message
  /// keeps going on the lock screen / notification. Uses the last reported
  /// tick, not a live bridge query: the WebView may already be suspending.
  void _onAppHidden() {
    if (_mode != MediaMode.video || !_video.isPlaying || _switching) return;
    final twin = _audioTwin();
    if (twin == null) {
      _owesBackgroundNote = true;
      return;
    }
    _handOffToAudio(twin, _video.audioPosition);
  }

  void _onAppShown() {
    if (!_owesBackgroundNote || !mounted) return;
    _owesBackgroundNote = false;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text(
          'Video pauses in the background; this message has no audio '
          'version.',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// The audio recording of the message on screen. See [_audioTwinOf].
  Sermon? _audioTwin() => _audioTwinOf(_sermon);

  /// The audio recording of [sermon]: itself when it carries one, else the
  /// library's mp3 of the same video.
  Sermon? _audioTwinOf(Sermon sermon) {
    if (sermon.hasAudio) return sermon;
    final videoId = sermon.videoId;
    if (videoId == null || videoId.isEmpty) return null;
    final library = ref.read(sermonsProvider).valueOrNull ?? const <Sermon>[];
    for (final candidate in library) {
      if (candidate.hasAudio && candidate.videoId == videoId) return candidate;
    }
    return null;
  }

  /// Puts [sermon] in place of any other variant of its message in
  /// [_queueItems], so a queue built around it (audio after a twin swap,
  /// video after the engine moved) finds it where the member launched it,
  /// instead of collapsing to a one-item queue.
  void _adoptIntoQueue(Sermon sermon) {
    if (_queueItems.any((s) => s.id == sermon.id)) return;
    _queueItems = [
      for (final s in _queueItems) _sameMessage(s, sermon) ? sermon : s,
    ];
  }

  // ── Queue (video mode) ─────────────────────────────────────────────────────

  /// The video-mode queue: any entry with a medium to play.
  PlaybackQueue get _videoQueue =>
      PlaybackQueue.from(_sermon, _queueItems, _playable);

  static bool _playable(Sermon s) => s.hasAudio || s.hasVideo;

  /// Makes [added] (what the member queued) play straight after [sermon] in
  /// [_queueItems], ahead of the rest.
  void _queueFor(Sermon sermon, List<Sermon> added) {
    if (added.isEmpty) return;
    final queue = PlaybackQueue.from(
      sermon,
      _queueItems,
      _playable,
    ).carrying(added);
    _queueItems = queue.items;
    _yours = {for (final s in queue.yours) s.id};
  }

  /// Takes the audio engine's [queue] as this screen's, less the message
  /// Autoplay picked: the engine picks its own again.
  void _adopt(PlaybackQueue queue) {
    _queueItems = queue.withPick(null).items;
    _queueTitle = queue.title;
    _yours = {for (final s in queue.yours) s.id};
  }

  /// Opens [target] in place: video when it has one, else hands it to audio.
  void _openInVideoMode(Sermon target) {
    _video
      ..savePosition()
      ..stop();
    if (target.hasVideo) {
      setState(() => _sermon = target);
      _video.start(
        target,
        startAt: _savedAudioPoint(target) + _video.offsetFor(target),
      );
      return;
    }
    setState(() {
      _sermon = target;
      _mode = MediaMode.audio;
    });
    _startAudio(target);
  }

  /// Follows the audio engine through its queue (Next, lock-screen skip,
  /// auto-advance, Play next and the other edits), so the title, artwork and
  /// notes always match what plays, and the member's edits survive a switch
  /// to Watch and back.
  ///
  /// The engine owns the order. The launch list only lends it the
  /// video-only entries the audio queue cannot hold, each kept after the
  /// entry it followed, so video's Previous / Next can still reach them.
  /// Playback that moved outside the list replaces it.
  void _followAudioQueue(PlaybackQueue? queue) {
    if (queue == null || _mode != MediaMode.audio || !mounted) return;
    final current = queue.current;
    final launched = _queueItems;
    _adopt(queue);
    if (launched.any((s) => _sameMessage(s, current))) {
      _queueItems = PlaybackQueue.mergeLaunchList(_queueItems, [
        for (final s in launched) _sameMessage(s, current) ? current : s,
      ], (s) => !s.hasAudio && !queue.items.any((e) => _sameMessage(e, s)));
    }
    if (current.id != _sermon.id) {
      setState(() => _sermon = current);
    }
  }

  /// How the notes sheet binds to the video engine, or null in audio mode —
  /// the sheet's own audio-service default is already the audio engine.
  NoteTimelineBinding? _videoNoteBinding() =>
      _mode == MediaMode.video ? _video.noteBinding() : null;

  /// The active engine's position for a share link, on the AUDIO timeline
  /// so one link means the same moment in audio and in video.
  Duration _sharePosition() {
    if (_mode == MediaMode.video) return _video.audioPosition;
    final playing = _audio.currentSermon;
    return playing != null && _sameMessage(playing, _sermon)
        ? _audio.position
        : Duration.zero;
  }

  // ── More to play ───────────────────────────────────────────────────────────

  /// Plays [target], a suggestion under the player, in place, as a tap in
  /// Messages would: the rest of its series follows it, and what the member
  /// queued themselves still plays next.
  void _openSuggestion(Sermon target) {
    _scrollToTop();
    final added = _mode == MediaMode.video
        ? _videoQueue.marking(_yours).yours
        : _audio.queue?.yours ?? const <Sermon>[];
    _queueItems = seriesQueue(ref, target);
    _queueTitle = target.series?.trim();
    _yours = const {};
    _queueFor(target, [
      for (final s in added)
        if (s.id != target.id) s,
    ]);
    if (_mode == MediaMode.video) {
      _openInVideoMode(target);
      return;
    }
    if (target.hasAudio) {
      setState(() => _sermon = target);
      _startAudio(target);
      return;
    }
    // A video-only message: video takes over in place, as in the toggle.
    unawaited(_audio.stop());
    setState(() {
      _sermon = target;
      _mode = MediaMode.video;
    });
    _video.start(
      target,
      startAt: _savedAudioPoint(target) + _video.offsetFor(target),
    );
  }

  /// Brings the new message's artwork and controls back into view.
  void _scrollToTop() {
    if (!_scroll.hasClients || _scroll.offset == 0) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(0);
    } else {
      unawaited(
        _scroll.animateTo(
          0,
          duration: KMotion.fast,
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  // ── Layout ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<PlaybackQueue?>>(
      playbackQueueProvider,
      (_, next) => _followAudioQueue(next.valueOrNull),
    );
    // Something else took the sound (a clip, the Home video unmuted, audio
    // resumed from the lock screen): the message video pauses.
    ref.listen(soundFocusProvider, (_, owner) {
      if (owner != null &&
          owner != _video.soundOwner &&
          _mode == MediaMode.video) {
        _video.pause();
      }
    });
    final isVideo = _mode == MediaMode.video;
    if (isVideo && !_sermon.hasAudio) {
      // A video-only variant finds its audio twin, and the videoStart it
      // carries, in the library: follow the library as it arrives so the
      // Audio option appears and positions map through the right offset.
      ref.watch(sermonsProvider);
      _video.refreshOffset();
    }
    final k = context.k;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final nextPart = ref.watch(nextInSeriesProvider(_sermon));
    final related = ref.watch(relatedMessagesProvider(_sermon));
    final explore = PlayerExplore(context: context, ref: ref, sermon: _sermon);
    final exploreTiles = explore.tiles();

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: kClear(k.bg),
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: k.bg,
        body: Column(
          children: [
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  PlayerTopBar(
                    onClose: () => Navigator.of(context).pop(),
                    sermon: _sermon,
                    openCollection: explore.collection,
                    onMore: () => unawaited(
                      showPlayerMoreSheet(
                        context,
                        _sermon,
                        listening: _mode == MediaMode.audio,
                      ),
                    ),
                  ),
                  // The video stays pinned outside the scrollable so a
                  // swipe on the picture never scrolls the page out from
                  // under playback (tester feedback); everything below
                  // it still scrolls.
                  if (isVideo)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        KSpace.gutter,
                        KSpace.md,
                        KSpace.gutter,
                        0,
                      ),
                      child: PlayerVideoSurface(
                        videoId: _sermon.videoId!,
                        controller: _video.controller,
                        webStartSeconds: _video.webStartSeconds,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: SafeArea(
                top: false,
                // Clamping: the page only scrolls when it truly overflows
                // and never rubber-bands the artwork (tester feedback).
                child: Stack(
                  key: _viewportKey,
                  children: [
                    SingleChildScrollView(
                      key: const Key('player-scroll'),
                      controller: _scroll,
                      physics: const ClampingScrollPhysics(),
                      padding: const EdgeInsets.only(bottom: KSpace.section),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Only as tall as its content, so the About card
                          // below peeks into view and the page reads as
                          // one that continues.
                          KeyedSubtree(
                            key: const Key('player-main'),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    KSpace.gutter,
                                    KSpace.md,
                                    KSpace.gutter,
                                    KSpace.x3,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      if (!isVideo) ...[
                                        PlayerArtwork(sermon: _sermon),
                                        const SizedBox(height: KSpace.gutter),
                                      ],
                                      PlayerHeader(
                                        sermon: _sermon,
                                        downloadable: _audioTwin() ?? _sermon,
                                        openCollection: explore.collection,
                                        action: MediaModeToggle(
                                          sermon: isVideo
                                              ? _sermon.copyWith(
                                                  audioUrl:
                                                      _audioTwin()?.audioUrl,
                                                )
                                              : _sermon,
                                          activeMode: _mode,
                                          onSelect: (mode) =>
                                              unawaited(_switchMode(mode)),
                                        ),
                                      ),
                                      const SizedBox(height: KSpace.x3),
                                      if (isVideo)
                                        _buildVideoTransport()
                                      else
                                        KeyedSubtree(
                                          key: _transportKey,
                                          child: _buildAudioTransport(),
                                        ),
                                    ],
                                  ),
                                ),
                                // Full width: the chips scroll to the
                                // screen's edge.
                                PlayerActions(
                                  sermon: _sermon,
                                  timeline: _videoNoteBinding(),
                                  asVideo: isVideo,
                                  positionOf: _sharePosition,
                                ),
                                const SizedBox(height: KSpace.x3),
                              ],
                            ),
                          ),
                          // Below the player, Spotify-style panels: about the
                          // message, its series' next part, more like it,
                          // where to explore.
                          if ((_sermon.description?.trim() ?? '').isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: KSpace.md),
                              child: PlayerDiscoveryPanel(
                                child: AboutMessageCard(
                                  sermon: _sermon,
                                  onSeries: explore.series(),
                                ),
                              ),
                            ),
                          if (nextPart != null)
                            Padding(
                              padding: const EdgeInsets.only(top: KSpace.xl),
                              child: PlayerDiscoveryPanel(
                                child: SuggestedMessages(
                                  key: const Key('player-next-part'),
                                  title: 'Next in this series',
                                  sermons: [nextPart],
                                  onOpen: _openSuggestion,
                                  onSeeAll: explore.series(),
                                ),
                              ),
                            ),
                          if (related.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: KSpace.xl),
                              child: PlayerDiscoveryPanel(
                                child: SuggestedMessages(
                                  key: const Key('player-related'),
                                  title: 'You might also like',
                                  sermons: related,
                                  onOpen: _openSuggestion,
                                  onSeeAll: explore.theme(),
                                ),
                              ),
                            ),
                          if (exploreTiles.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: KSpace.xl),
                              child: PlayerDiscoveryPanel(
                                child: ExploreMessagesRow(tiles: exploreTiles),
                              ),
                            ),
                        ],
                      ),
                    ),

                    // Audio: once the transport scrolls away, a compact bar
                    // keeps the message and play/pause at the top (video keeps
                    // its picture pinned above, so it needs none).
                    if (!isVideo)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          ignoring: !_compact,
                          child: AnimatedOpacity(
                            opacity: _compact ? 1 : 0,
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : KMotion.fast,
                            child: CompactPlayerBar(
                              sermon: _sermon,
                              onTap: _scrollToTop,
                              onRestart: () => _startAudio(_sermon),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Audio transport: the existing just_audio streams — no extra polling.
  Widget _buildAudioTransport() {
    final position = ref.watch(positionProvider).valueOrNull ?? Duration.zero;
    final duration = ref.watch(durationProvider).valueOrNull ?? Duration.zero;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlaybackErrorBanner(sermonId: _sermon.id),
        SeekBar(
          position: position,
          duration: duration,
          onSeek: _audio.seek,
          pins: _notePins(),
          friendNotes: _friendNotes(),
          seed: _sermon.id.hashCode,
        ),
        const SizedBox(height: KSpace.x3),
        PlayerControls(onRestart: () => _startAudio(_sermon)),
      ],
    );
  }

  Widget _buildVideoTransport() {
    final problem = _video.problem;
    final banner = problem == null
        ? null
        : VideoErrorBanner(
            problem: problem,
            onListen: _audioTwin() == null
                ? null
                : () => unawaited(_switchMode(MediaMode.audio)),
            onRetry: _video.retry,
          );
    final pins = _notePins();
    final friendNotes = _friendNotes();
    MediaPlayerScreen.debugLastVideoPins = pins;
    final controller = _video.controller;
    if (controller == null) {
      // Web iframe (and the test seam) have no JS bridge; the embed's native
      // YouTube controls are the transport there.
      return banner ?? const SizedBox.shrink();
    }
    final queue = _videoQueue;
    final repeatOn = ref.watch(repeatOneProvider).valueOrNull ?? false;
    final speed = ref.watch(playbackSpeedProvider).valueOrNull ?? 1.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?banner,
        VideoTransport(
          controller: controller,
          queue: queue,
          speed: speed,
          repeatOn: repeatOn,
          pins: pins,
          friendNotes: friendNotes,
          onSetSpeed: (value) {
            _video.setSpeed(value);
            // One persisted rate for both engines.
            unawaited(_audio.setSpeed(value));
          },
          onToggleRepeat: () => unawaited(_audio.setRepeatOne(!repeatOn)),
          onRestart: _video.restart,
          onOpen: _openInVideoMode,
        ),
      ],
    );
  }
}
