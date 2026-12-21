import 'package:flutter/foundation.dart';

import 'package:kharis_app/shared/models/sermon.dart';

/// What the Previous control does at a given playback position.
enum PreviousAction {
  /// Seek the current message back to its start.
  restart,

  /// Move to the preceding message in the queue.
  previousItem,

  /// Nothing to do: first message, already at its start.
  none,
}

/// The ordered list of messages the member launched playback from, and where
/// in it they are. Pure data, so the Spotify-style Previous / Next rules are
/// testable without an audio engine.
///
/// Only playable entries are kept: the audio queue holds messages with an
/// audio recording, and duplicates (the same id twice) collapse to the first.
@immutable
class PlaybackQueue {
  const PlaybackQueue._(this.items, this.index);

  /// Previous restarts the current message instead of stepping back once
  /// playback is past this point.
  static const Duration restartThreshold = Duration(seconds: 3);

  /// Builds the queue for playing [sermon] out of [source].
  ///
  /// [source] is the list the member tapped in (a playlist, search results,
  /// the Messages list). When [sermon] is not in it, or [source] is null, the
  /// queue is just [sermon]: Next and Previous are then disabled rather than
  /// jumping somewhere unrelated.
  factory PlaybackQueue.from(
    Sermon sermon, [
    List<Sermon>? source,
    bool Function(Sermon)? playable,
  ]) {
    final accept = playable ?? (Sermon s) => s.hasAudio;
    final seen = <String>{};
    final items = <Sermon>[];
    for (final item in source ?? const <Sermon>[]) {
      if (!accept(item) || !seen.add(item.id)) continue;
      items.add(item.id == sermon.id ? sermon : item);
    }
    final index = items.indexWhere((s) => s.id == sermon.id);
    if (index < 0) return PlaybackQueue._(List.unmodifiable([sermon]), 0);
    return PlaybackQueue._(List.unmodifiable(items), index);
  }

  final List<Sermon> items;
  final int index;

  Sermon get current => items[index];

  bool get hasNext => index < items.length - 1;
  bool get hasPrevious => index > 0;

  Sermon? get next => hasNext ? items[index + 1] : null;
  Sermon? get previous => hasPrevious ? items[index - 1] : null;

  /// Spotify semantics: past [restartThreshold] Previous restarts the current
  /// message; otherwise it steps back, and at the first message it does
  /// nothing.
  PreviousAction previousAction(Duration position) {
    if (position > restartThreshold) return PreviousAction.restart;
    return hasPrevious ? PreviousAction.previousItem : PreviousAction.none;
  }

  /// Whether Previous is actionable at [position].
  bool canGoPrevious(Duration position) =>
      previousAction(position) != PreviousAction.none;

  /// The same queue positioned at [newIndex].
  PlaybackQueue moveTo(int newIndex) {
    RangeError.checkValidIndex(newIndex, items, 'newIndex');
    return PlaybackQueue._(items, newIndex);
  }

  /// The audio queue's [engine] order with the entries of [launch] it cannot
  /// hold (those [keep] accepts, such as video-only messages) put back, each
  /// just before the launch entry that followed it (at the end when none of
  /// those is left). A message added with Play next so stays next.
  ///
  /// The audio engine owns the queue and every edit to it (Play next, Add to
  /// queue, Remove, Move); the player keeps the launch list only so Previous
  /// and Next in video mode can still reach messages with no audio.
  static List<Sermon> mergeLaunchList(
    List<Sermon> engine,
    List<Sermon> launch,
    bool Function(Sermon) keep,
  ) {
    final inEngine = {for (final s in engine) s.id};
    final merged = [...engine];
    String? before;
    for (final s in launch.reversed) {
      if (inEngine.contains(s.id)) {
        before = s.id;
        continue;
      }
      if (!keep(s) || merged.any((m) => m.id == s.id)) continue;
      final at = before == null
          ? merged.length
          : merged.indexWhere((m) => m.id == before);
      merged.insert(at, s);
      before = s.id;
    }
    return merged;
  }

  /// The messages after the current one, in play order.
  List<Sermon> get upNext => items.sublist(index + 1);

  /// The messages before the current one, oldest first.
  List<Sermon> get earlier => items.sublist(0, index);

  /// [sermon] placed straight after the current message ("Play next").
  ///
  /// A message already elsewhere in the queue moves rather than appearing
  /// twice. The current message itself is left where it is.
  PlaybackQueue playNext(Sermon sermon) {
    if (sermon.id == current.id) return this;
    final rest = [
      for (final s in items)
        if (s.id != sermon.id) s,
    ];
    final at = rest.indexWhere((s) => s.id == current.id);
    rest.insert(at + 1, sermon);
    return PlaybackQueue._(List.unmodifiable(rest), at);
  }

  /// [sermon] at the end of the queue ("Add to queue").
  ///
  /// A message already coming up keeps its place. One already played (or the
  /// current one) is left alone if current, otherwise moved to the end so it
  /// plays again.
  PlaybackQueue add(Sermon sermon) {
    if (sermon.id == current.id || upNext.any((s) => s.id == sermon.id)) {
      return this;
    }
    final rest = [
      for (final s in items)
        if (s.id != sermon.id) s,
      sermon,
    ];
    return PlaybackQueue._(
      List.unmodifiable(rest),
      rest.indexWhere((s) => s.id == current.id),
    );
  }

  /// The queue without the entry at [at]. The current message cannot be
  /// removed; asking to returns the queue unchanged.
  PlaybackQueue removeAt(int at) {
    RangeError.checkValidIndex(at, items, 'at');
    if (at == index) return this;
    final rest = [...items]..removeAt(at);
    return PlaybackQueue._(
      List.unmodifiable(rest),
      at < index ? index - 1 : index,
    );
  }

  /// The queue with nothing after the current message (Clear Up next).
  PlaybackQueue clearUpNext() => hasNext
      ? PlaybackQueue._(List.unmodifiable(items.sublist(0, index + 1)), index)
      : this;

  /// The queue with the entry at [from] moved to [to] (both indexes into
  /// [items]). The current message stays current wherever it ends up.
  PlaybackQueue move(int from, int to) {
    RangeError.checkValidIndex(from, items, 'from');
    RangeError.checkValidIndex(to, items, 'to');
    if (from == to) return this;
    final reordered = [...items];
    reordered.insert(to, reordered.removeAt(from));
    return PlaybackQueue._(
      List.unmodifiable(reordered),
      reordered.indexWhere((s) => s.id == current.id),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PlaybackQueue &&
      other.index == index &&
      listEquals(
        other.items.map((s) => s.id).toList(),
        items.map((s) => s.id).toList(),
      );

  @override
  int get hashCode =>
      Object.hash(index, Object.hashAll(items.map((s) => s.id)));
}
