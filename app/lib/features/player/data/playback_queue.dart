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

/// What plays, in order, and where in it the member is. Pure data, so the
/// Spotify-style Previous / Next rules are testable without an audio engine.
///
/// What comes after the current message is in up to three runs, always in
/// this order:
/// 1. [yours]: what the member added with Play next or Add to queue;
/// 2. [rest]: the rest of what they launched from (a series, a theme, a
///    collection), named by [title];
/// 3. [pick]: the one message Autoplay adds once nothing else is left.
///
/// Only playable entries are kept: the audio queue holds messages with an
/// audio recording, and duplicates (the same id twice) collapse to the first.
@immutable
class PlaybackQueue {
  const PlaybackQueue._(
    this.items,
    this.index, {
    this.queued = 0,
    this.picked = false,
    this.title,
  });

  /// Previous restarts the current message instead of stepping back once
  /// playback is past this point.
  static const Duration restartThreshold = Duration(seconds: 3);

  /// Builds the queue for playing [sermon] out of [source].
  ///
  /// [source] is the list the member tapped in (a playlist, search results,
  /// the Messages list). When [sermon] is not in it, or [source] is null, the
  /// queue is just [sermon]: Next and Previous are then disabled rather than
  /// jumping somewhere unrelated. [title] names [source].
  factory PlaybackQueue.from(
    Sermon sermon, [
    List<Sermon>? source,
    bool Function(Sermon)? playable,
    String? title,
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
    return PlaybackQueue._(List.unmodifiable(items), index, title: title);
  }

  final List<Sermon> items;
  final int index;

  /// How many of the messages straight after the current one are [yours].
  final int queued;

  /// Whether the last message is Autoplay's [pick].
  final bool picked;

  /// What [rest] is the rest of ("The Portraits Of Christ"); null when the
  /// list it came from has no name.
  final String? title;

  PlaybackQueue _with(
    List<Sermon> items,
    int index, {
    int? queued,
    bool? picked,
  }) => PlaybackQueue._(
    List.unmodifiable(items),
    index,
    queued: queued ?? this.queued,
    picked: picked ?? this.picked,
    title: title,
  );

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

  /// The same queue positioned at [newIndex]. Messages of [yours] passed on
  /// the way are played; going back, the messages stepped over come before
  /// [yours] again, so they count as part of it.
  PlaybackQueue moveTo(int newIndex) {
    RangeError.checkValidIndex(newIndex, items, 'newIndex');
    final left = queued - (newIndex - index);
    return PlaybackQueue._(
      items,
      newIndex,
      queued: queued == 0 || left < 0 ? 0 : left,
      picked: picked && newIndex < items.length - 1,
      title: title,
    );
  }

  /// The queue made ready for a jump to the entry at [target], past [yours]:
  /// [yours] moves to straight after it, so what the member added still
  /// plays next. The target ends up at the returned index.
  (PlaybackQueue, int) jumpingTo(int target) {
    RangeError.checkValidIndex(target, items, 'target');
    final yoursEnd = index + queued;
    if (queued == 0 || target <= yoursEnd) return (this, target);
    return (
      _with(
        [
          ...items.sublist(0, index + 1),
          ...items.sublist(yoursEnd + 1, target + 1),
          ...yours,
          ...items.sublist(target + 1),
        ],
        index,
        queued: target - index,
        // Jumped to, Autoplay's pick is just the message playing.
        picked: picked && target < items.length - 1,
      ),
      target - queued,
    );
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

  /// What the member added, in play order: always first after the current
  /// message.
  List<Sermon> get yours => items.sublist(index + 1, index + 1 + queued);

  /// The rest of the list playback was launched from.
  List<Sermon> get rest =>
      items.sublist(index + 1 + queued, items.length - (picked ? 1 : 0));

  /// The message Autoplay plays once nothing else is left, if there is one.
  Sermon? get pick => picked ? items.last : null;

  /// The messages before the current one, oldest first.
  List<Sermon> get earlier => items.sublist(0, index);

  /// [sermon] placed straight after the current message ("Play next"), at
  /// the head of [yours].
  ///
  /// A message already elsewhere in the queue moves rather than appearing
  /// twice. The current message itself is left where it is.
  PlaybackQueue playNext(Sermon sermon) => _insertYours(sermon, first: true);

  /// [sermon] at the end of [yours] ("Add to queue"), so it plays before the
  /// rest of the series or list.
  ///
  /// A message already in [yours] keeps its place, and the current one is
  /// left alone. One elsewhere in the queue moves.
  PlaybackQueue add(Sermon sermon) => yours.any((s) => s.id == sermon.id)
      ? this
      : _insertYours(sermon, first: false);

  PlaybackQueue _insertYours(Sermon sermon, {required bool first}) {
    if (sermon.id == current.id) return this;
    final at = items.indexWhere((s) => s.id == sermon.id);
    final without = at < 0 ? this : removeAt(at);
    final place = without.index + 1 + (first ? 0 : without.queued);
    return without._with(
      [...without.items]..insert(place, sermon),
      without.index,
      queued: without.queued + 1,
    );
  }

  /// This queue with [added] at the head of what comes next, as [yours]:
  /// carries the member's own queue over to a new launch.
  PlaybackQueue carrying(List<Sermon> added) {
    var queue = this;
    for (final sermon in added) {
      queue = queue.add(sermon);
    }
    return queue;
  }

  /// This queue with the messages in [ids] marked as the member's own again,
  /// for one rebuilt from a plain list of its messages.
  PlaybackQueue marking(Set<String> ids) => _with(
    items,
    index,
    queued: upNext.lastIndexWhere((s) => ids.contains(s.id)) + 1,
    picked: false,
  );

  /// This queue with [sermon] at the very end as Autoplay's [pick], or with
  /// no pick when null. The message is never one already in the queue.
  PlaybackQueue withPick(Sermon? sermon) {
    final bare = picked
        ? _with(items.sublist(0, items.length - 1), index, picked: false)
        : this;
    if (sermon == null || bare.items.any((s) => s.id == sermon.id)) {
      return bare;
    }
    return bare._with([...bare.items, sermon], index, picked: true);
  }

  /// The queue without the entry at [at]. The current message cannot be
  /// removed; asking to returns the queue unchanged.
  PlaybackQueue removeAt(int at) {
    RangeError.checkValidIndex(at, items, 'at');
    if (at == index) return this;
    return _with(
      [...items]..removeAt(at),
      at < index ? index - 1 : index,
      queued: _isYours(at) ? queued - 1 : queued,
      picked: picked && at != items.length - 1,
    );
  }

  bool _isYours(int at) => at > index && at <= index + queued;

  /// The queue without [yours].
  PlaybackQueue clearYours() => queued == 0
      ? this
      : _with(
          [...items]..removeRange(index + 1, index + 1 + queued),
          index,
          queued: 0,
        );

  /// The queue without [rest].
  PlaybackQueue clearRest() => rest.isEmpty
      ? this
      : _with(
          [...items]
            ..removeRange(index + 1 + queued, items.length - (picked ? 1 : 0)),
          index,
        );

  /// The queue with the entry at [from] moved to [to] (both indexes into
  /// [items]). The current message stays current wherever it ends up. One
  /// moved into [yours] becomes the member's own, one moved out of it stops
  /// being so.
  PlaybackQueue move(int from, int to) {
    RangeError.checkValidIndex(from, items, 'from');
    RangeError.checkValidIndex(to, items, 'to');
    if (from == to) return this;
    final reordered = [...items];
    reordered.insert(to, reordered.removeAt(from));
    final at = reordered.indexWhere((s) => s.id == current.id);
    final was = _isYours(from);
    final into = to > at && to <= at + (was ? queued : queued + 1);
    return _with(
      reordered,
      at,
      queued: from == index
          ? 0
          : queued + (into && !was ? 1 : 0) - (was && !into ? 1 : 0),
      picked: picked && reordered.last.id == items.last.id,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PlaybackQueue &&
      other.index == index &&
      other.queued == queued &&
      other.picked == picked &&
      other.title == title &&
      listEquals(
        other.items.map((s) => s.id).toList(),
        items.map((s) => s.id).toList(),
      );

  @override
  int get hashCode =>
      Object.hash(index, queued, Object.hashAll(items.map((s) => s.id)));
}
