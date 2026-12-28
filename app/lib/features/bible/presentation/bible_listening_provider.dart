import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kharis_app/features/home/data/bible_repository.dart';
import 'package:kharis_app/features/home/data/kharis_bible_api.dart';
import 'package:kharis_app/shared/providers/bible_provider.dart';
import 'package:kharis_app/shared/providers/onboarding_provider.dart';
import 'package:kharis_app/shared/providers/sound_focus_provider.dart';

enum ListeningStatus { loading, playing, paused, finished, failed }

/// The chapter being listened to.
@immutable
class BibleListening {
  const BibleListening({
    required this.chapter,
    required this.version,
    required this.status,
    this.audio,
    this.verse,
    this.position = Duration.zero,
    this.duration,
  });

  final BibleLocation chapter;
  final BibleVersion version;
  final ListeningStatus status;
  final BibleAudio? audio;

  /// The verse being read; null before the first, or without timing.
  final int? verse;

  /// To the second.
  final Duration position;
  final Duration? duration;

  /// Whether another chapter opened now should be played too.
  bool get carriesOn =>
      status != ListeningStatus.paused && status != ListeningStatus.failed;

  bool isFor(BibleLocation location, int bibleId) =>
      version.id == bibleId && chapter.sameChapter(location);

  BibleListening copyWith({
    ListeningStatus? status,
    BibleAudio? audio,
    int? verse,
    Duration? position,
    Duration? duration,
  }) => BibleListening(
    chapter: chapter,
    version: version,
    status: status ?? this.status,
    audio: audio ?? this.audio,
    verse: verse ?? this.verse,
    position: position ?? this.position,
    duration: duration ?? this.duration,
  );
}

/// How the member listens, remembered on this device.
@immutable
class ListeningPreferences {
  const ListeningPreferences({
    this.style = BibleAudioStyle.drama,
    this.speed = 1,
  });

  final BibleAudioStyle style;
  final double speed;
}

class ListeningPreferencesController
    extends StateNotifier<ListeningPreferences> {
  ListeningPreferencesController(this._prefs) : super(_load(_prefs));

  final SharedPreferences _prefs;

  static const styleKey = 'bible_audio_style';
  static const speedKey = 'bible_audio_speed';
  static const speeds = <double>[0.75, 1, 1.25, 1.5];

  static ListeningPreferences _load(SharedPreferences prefs) =>
      ListeningPreferences(
        style: prefs.getString(styleKey) == BibleAudioStyle.plain.name
            ? BibleAudioStyle.plain
            : BibleAudioStyle.drama,
        speed: prefs.getDouble(speedKey) ?? 1,
      );

  Future<void> setStyle(BibleAudioStyle style) {
    state = ListeningPreferences(style: style, speed: state.speed);
    return _prefs.setString(styleKey, style.name);
  }

  Future<void> setSpeed(double speed) {
    state = ListeningPreferences(style: state.style, speed: speed);
    return _prefs.setDouble(speedKey, speed);
  }
}

final listeningPreferencesProvider =
    StateNotifierProvider<ListeningPreferencesController, ListeningPreferences>(
      (ref) =>
          ListeningPreferencesController(ref.watch(sharedPreferencesProvider)),
    );

/// The one player for chapters read aloud, kept for the life of the app.
/// Stopping it already lets go of the platform's player.
final _playerProvider = Provider<AudioPlayer>((ref) => AudioPlayer());

/// Plays a chapter read aloud and says which verse is being read. One
/// chapter at a time; null when nothing is open. It takes the sound from a
/// message or video when it starts, and pauses when one of them starts.
class BibleListeningController extends StateNotifier<BibleListening?> {
  BibleListeningController(this._ref)
    : _focus = _ref.read(soundFocusProvider.notifier),
      super(null) {
    _ref
      ..listen(soundFocusProvider, (_, owner) {
        if (owner != null && owner != this) unawaited(pause());
      })
      ..listen(listeningPreferencesProvider, (previous, next) {
        if (previous?.speed != next.speed) {
          unawaited(_player?.setSpeed(next.speed));
        }
        final open = state;
        if (open != null && previous?.style != next.style) {
          unawaited(play(open.chapter, open.version));
        }
      });
  }

  final Ref _ref;
  final SoundFocus _focus;
  AudioPlayer? _player;
  final _subscriptions = <StreamSubscription<Object?>>[];

  /// Counts opens, so an answer for a chapter since left is dropped.
  int _serial = 0;

  AudioPlayer _open() {
    final existing = _player;
    if (existing != null) return existing;
    final player = _ref.read(_playerProvider);
    _player = player;
    _subscriptions
      ..add(player.positionStream.listen(_onPosition))
      ..add(player.playerStateStream.listen(_onState))
      ..add(player.errorStream.listen((_) => _fail()));
    return player;
  }

  /// Opens [chapter] and plays it from the start.
  Future<void> play(BibleLocation chapter, BibleVersion version) async {
    final serial = ++_serial;
    state = BibleListening(
      chapter: chapter.wholeChapter,
      version: version,
      status: ListeningStatus.loading,
    );
    final player = _open();
    final preferences = _ref.read(listeningPreferencesProvider);
    try {
      await player.stop();
      final audio = await _ref
          .read(bibleRepositoryProvider)
          .getAudio(chapter, bibleId: version.id, style: preferences.style);
      if (!mounted || serial != _serial) return;
      final duration = await player.setUrl(audio.url);
      await player.setSpeed(preferences.speed);
      if (!mounted || serial != _serial) return;
      state = state?.copyWith(audio: audio, duration: duration);
      _start(player);
    } on Object {
      if (mounted && serial == _serial) _fail();
    }
  }

  void _start(AudioPlayer player) {
    _focus.claim(this);
    // Completes only when playback ends, so it is not awaited.
    unawaited(player.play());
  }

  Future<void> toggle() async {
    final open = state;
    final player = _player;
    if (open == null || player == null) return;
    switch (open.status) {
      case ListeningStatus.playing:
        await pause();
      case ListeningStatus.paused:
        _start(player);
      case ListeningStatus.finished:
        await player.seek(Duration.zero);
        _start(player);
      case ListeningStatus.failed:
        await play(open.chapter, open.version);
      case ListeningStatus.loading:
        break;
    }
  }

  Future<void> pause() async => _player?.pause();

  /// Goes to the start of [verse], when its place is known.
  Future<void> seekToVerse(int verse) async {
    final place = state?.audio?.verseStarts
        .where((v) => v.verse == verse)
        .firstOrNull;
    if (place != null) await _player?.seek(place.start);
  }

  /// Closes the player.
  Future<void> stop() async {
    _serial++;
    state = null;
    _focus.release(this);
    await _player?.stop();
  }

  bool get _isOpen =>
      mounted &&
      state?.audio != null &&
      state?.status != ListeningStatus.failed;

  void _onPosition(Duration position) {
    if (!_isOpen) return;
    final open = state!;
    final verse = open.audio!.verseAt(position);
    final second = Duration(seconds: position.inSeconds);
    if (verse == open.verse && second == open.position) return;
    state = open.copyWith(verse: verse, position: second);
  }

  void _onState(PlayerState player) {
    if (!_isOpen) return;
    final status = switch (player.processingState) {
      ProcessingState.completed => ListeningStatus.finished,
      ProcessingState.idle => state!.status,
      ProcessingState.loading || ProcessingState.buffering =>
        player.playing ? ListeningStatus.loading : ListeningStatus.paused,
      ProcessingState.ready =>
        player.playing ? ListeningStatus.playing : ListeningStatus.paused,
    };
    if (status == state!.status) return;
    if (status == ListeningStatus.paused) _focus.release(this);
    if (status == ListeningStatus.finished) unawaited(_player?.pause());
    state = state!.copyWith(status: status);
  }

  void _fail() {
    if (!mounted || state == null) return;
    _focus.release(this);
    unawaited(_player?.stop());
    state = state!.copyWith(status: ListeningStatus.failed);
  }

  @override
  void dispose() {
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
    unawaited(_player?.stop());
    // Watchers of the sound may be mid-build when the reader closes.
    final focus = _focus;
    unawaited(Future.microtask(() => focus.release(this)));
    super.dispose();
  }
}

/// Lives while a reader is open; closing the reader ends the listening.
final bibleListeningProvider =
    StateNotifierProvider.autoDispose<
      BibleListeningController,
      BibleListening?
    >(BibleListeningController.new);
