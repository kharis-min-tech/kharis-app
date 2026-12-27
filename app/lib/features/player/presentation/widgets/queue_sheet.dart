import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/features/messages/presentation/message_list.dart';
import 'package:kharis_app/features/player/data/audio_player_service.dart';
import 'package:kharis_app/features/player/data/playback_history.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_controls.dart';
import 'package:kharis_app/features/playlists/presentation/widgets/library_sheets.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

/// The queue, opened from the player's Queue chip.
///
/// From the top: what was played earlier today, folded to one line (tap a
/// message to carry on from where it stopped); the message playing, with
/// Previous, Next and the time left; "Your queue", what the member added,
/// where a row drags by its handle and moves to the top or bottom on a long
/// press; "Next in …", the rest of the series or list they launched from,
/// folded to its first few; and Autoplay, its switch with the message it will
/// play. Every row plays when tapped, swipes away, and offers the same to
/// screen readers. Clear, on the first two, asks first.
///
/// Every edit goes to the audio engine, which owns the queue. The sheet shows
/// the edited queue straight away, so a dragged or swiped row does not jump
/// back for a frame while the engine catches up.
class QueueSheet extends ConsumerStatefulWidget {
  const QueueSheet({super.key, this.now});

  /// The clock "earlier today" is measured by. Null is the wall clock.
  final DateTime Function()? now;

  /// Shows the queue in a bottom sheet.
  static Future<void> show(BuildContext context) => showKBottomSheet<void>(
    context: context,
    title: 'Queue',
    builder: (_) => const QueueSheet(),
  );

  @override
  ConsumerState<QueueSheet> createState() => _QueueSheetState();
}

class _QueueSheetState extends ConsumerState<QueueSheet> {
  /// An edit made here that the engine has not announced yet.
  PlaybackQueue? _edited;
  bool _historyOpen = false;

  /// The rest of the list shows whole, not just its first [_restShown].
  bool _restOpen = false;
  static const int _restShown = 3;

  AudioPlayerService get _audio => ref.read(audioPlayerServiceProvider);

  PlaybackQueue? get _queue =>
      _edited ?? ref.read(playbackQueueProvider).valueOrNull;

  void _edit(PlaybackQueue edited, Future<void> Function() apply) {
    setState(() => _edited = edited);
    unawaited(apply());
  }

  /// Moves one of the member's own messages to the top or bottom of them.
  void _moveUp(Sermon sermon, {required bool toTop}) {
    final queue = _queue;
    if (queue == null) return;
    final from = queue.items.indexWhere((s) => s.id == sermon.id);
    if (from <= queue.index) return;
    final to = queue.index + (toTop ? 1 : queue.queued);
    if (from == to) return;
    _edit(queue.move(from, to), () => _audio.moveInQueue(from, to));
  }

  /// Puts a message from the rest of the list at the top of the member's own.
  void _playNext(Sermon sermon) {
    final queue = _queue;
    if (queue == null) return;
    _edit(queue.playNext(sermon), () => _audio.playNext(sermon));
  }

  void _remove(Sermon sermon) {
    final queue = _queue;
    if (queue == null) return;
    final at = queue.items.indexWhere((s) => s.id == sermon.id);
    if (at <= queue.index) return;
    _edit(queue.removeAt(at), () => _audio.removeFromQueue(at));
  }

  /// A drag in Your queue from row [from] to row [target].
  void _reorder(int from, int target) {
    final queue = _queue;
    if (queue == null || target == from) return;
    final base = queue.index + 1;
    _edit(
      queue.move(base + from, base + target),
      () => _audio.moveInQueue(base + from, base + target),
    );
  }

  /// Asks, then empties Your queue, or ([rest]) the rest of the list.
  Future<void> _clear(int count, {required bool rest}) async {
    final what = count == 1
        ? 'This message comes'
        : 'These $count messages come';
    final confirmed = await showConfirmSheet(
      context,
      title: rest ? 'Clear the rest of this list?' : 'Clear your queue?',
      message: "$what off the queue. What's playing carries on.",
      confirmLabel: 'Clear',
    );
    final queue = _queue;
    if (!confirmed || !mounted || queue == null) return;
    if (rest) {
      _edit(queue.clearRest(), _audio.clearRest);
    } else {
      _edit(queue.clearYours(), _audio.clearYours);
    }
  }

  /// Plays [sermon] from the history: where it is in the queue, or else
  /// straight after the message playing.
  Future<void> _carryOn(Sermon sermon) async {
    final queue = _queue;
    final at = queue?.items.indexWhere((s) => s.id == sermon.id) ?? -1;
    if (at >= 0) return _audio.skipToQueueItem(at);
    if (await _audio.playNext(sermon)) await _audio.skipToNext();
  }

  Future<void> _options(Sermon sermon) async {
    final queue = _queue;
    if (queue == null) return;
    final at = queue.items.indexWhere((s) => s.id == sermon.id);
    if (at <= queue.index) return;
    final mine = at <= queue.index + queue.queued;
    final k = context.k;
    final choice = await showKBottomSheet<_QueueOption>(
      context: context,
      title: sermon.title,
      builder: (sheetContext) {
        void pick(_QueueOption option) =>
            Navigator.of(sheetContext).pop(option);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!mine)
              KListRow(
                key: const Key('queue-play-next'),
                title: 'Play next',
                leading: KIcon(KIcons.playCircle, color: k.muted),
                onTap: () => pick(_QueueOption.next),
              ),
            if (mine && at > queue.index + 1)
              KListRow(
                key: const Key('queue-move-top'),
                title: 'Move to top',
                leading: KIcon(KIcons.chevronUp, color: k.muted),
                onTap: () => pick(_QueueOption.top),
              ),
            if (mine && at < queue.index + queue.queued)
              KListRow(
                key: const Key('queue-move-bottom'),
                title: 'Move to bottom',
                leading: KIcon(KIcons.chevronDown, color: k.muted),
                onTap: () => pick(_QueueOption.bottom),
              ),
            KListRow(
              key: const Key('queue-remove'),
              title: 'Remove from queue',
              leading: KIcon(KIcons.close, color: k.muted),
              onTap: () => pick(_QueueOption.remove),
            ),
          ],
        );
      },
    );
    if (!mounted) return;
    switch (choice) {
      case _QueueOption.next:
        _playNext(sermon);
      case _QueueOption.top:
        _moveUp(sermon, toTop: true);
      case _QueueOption.bottom:
        _moveUp(sermon, toTop: false);
      case _QueueOption.remove:
        _remove(sermon);
      case null:
        return;
    }
  }

  /// Messages started today with an audio recording, oldest first, leaving
  /// out the one playing.
  List<Sermon> _earlierToday(PlaybackQueue queue) {
    final now = (widget.now ?? DateTime.now)();
    return ref
        .read(playbackHistoryProvider)
        .playedSince(DateTime(now.year, now.month, now.day))
        .where((s) => s.hasAudio && s.id != queue.current.id)
        .toList()
        .reversed
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(playbackQueueProvider, (_, _) {
      if (_edited != null) setState(() => _edited = null);
    });
    final k = context.k;
    final queue = _edited ?? ref.watch(playbackQueueProvider).valueOrNull;
    if (queue == null) {
      return Text(
        'Nothing is playing. Play a message and it shows here, with what '
        'comes after it.',
        style: KharisText.body.copyWith(color: k.muted),
      );
    }
    final played = _earlierToday(queue);
    final yours = queue.yours;
    final rest = queue.rest;
    final pick = queue.pick;
    final folded = !_restOpen && rest.length > _restShown + 1;
    final title = queue.title ?? '';
    final autoplay = ref.watch(autoplayProvider).valueOrNull ?? true;

    return CustomScrollView(
      shrinkWrap: true,
      slivers: [
        if (played.isNotEmpty) SliverToBoxAdapter(child: _history(played)),
        SliverToBoxAdapter(child: _NowPlaying(queue: queue)),
        if (yours.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: _heading(
              'Your queue',
              count: yours.length,
              clearKey: const Key('queue-clear'),
              onClear: () => unawaited(_clear(yours.length, rest: false)),
            ),
          ),
          SliverReorderableList(
            itemCount: yours.length,
            onReorderItem: _reorder,
            proxyDecorator: (child, _, _) => DecoratedBox(
              decoration: BoxDecoration(
                color: k.sheet,
                borderRadius: const BorderRadius.all(
                  Radius.circular(KRadius.tile),
                ),
                boxShadow: context.isDarkTheme
                    ? KShadow.floatingDark
                    : KShadow.floatingLight,
              ),
              child: Material(type: MaterialType.transparency, child: child),
            ),
            itemBuilder: (context, i) =>
                _row(queue, yours[i], queue.index + 1 + i, dragIndex: i),
          ),
        ],
        if (rest.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: _heading(
              title.isEmpty ? 'Next in this list' : 'Next in $title',
              count: rest.length,
              clearKey: const Key('queue-clear-rest'),
              onClear: () => unawaited(_clear(rest.length, rest: true)),
            ),
          ),
          SliverList.builder(
            itemCount: folded ? _restShown : rest.length,
            itemBuilder: (context, i) =>
                _row(queue, rest[i], queue.index + 1 + yours.length + i),
          ),
          if (folded)
            SliverToBoxAdapter(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: KTextLink(
                  key: const Key('queue-show-all'),
                  label: 'Show all ${rest.length}',
                  onTap: () => setState(() => _restOpen = true),
                ),
              ),
            ),
        ],
        if (!queue.hasNext)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: KSpace.x3),
              child: Text(
                'Nothing after this message. To add one, tap the three dots '
                'beside it in Messages.',
                key: const Key('queue-empty'),
                style: KharisText.meta.copyWith(color: k.muted),
              ),
            ),
          ),
        if (pick != null) ...[
          SliverToBoxAdapter(child: _heading('Then Autoplay')),
          SliverToBoxAdapter(child: _row(queue, pick, queue.items.length - 1)),
        ],
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: KSpace.x3),
            child: _AutoplayCard(
              value: autoplay,
              onChanged: (on) => unawaited(_audio.setAutoplay(on)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _history(List<Sermon> played) {
    final k = context.k;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: _historyOpen,
          child: InkWell(
            key: const Key('queue-history'),
            onTap: () => setState(() => _historyOpen = !_historyOpen),
            child: SizedBox(
              height: KSize.touchMin,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Earlier today · ${played.length}',
                      style: KharisText.meta.copyWith(color: k.muted),
                    ),
                  ),
                  KIcon(
                    _historyOpen ? KIcons.chevronUp : KIcons.chevronDown,
                    size: KSize.iconSm,
                    color: k.muted,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_historyOpen)
          for (final sermon in played)
            _QueueRow(
              key: ValueKey('queue-history-${sermon.id}'),
              sermon: sermon,
              history: true,
              onTap: () => unawaited(_carryOn(sermon)),
            ),
        const SizedBox(height: KSpace.md),
      ],
    );
  }

  /// One part's heading, with how many it holds and, given [onClear], Clear.
  Widget _heading(
    String title, {
    int? count,
    Key? clearKey,
    VoidCallback? onClear,
  }) {
    final k = context.k;
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.x3, bottom: KSpace.xs),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                count == null ? title : '$title \u00b7 $count',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: KharisText.meta.copyWith(
                  color: k.muted,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          if (onClear != null)
            KTextLink(
              key: clearKey,
              label: 'Clear',
              semanticLabel: 'Clear $title',
              onTap: onClear,
            ),
        ],
      ),
    );
  }

  /// The upcoming message at [at] in the queue. One of the member's own has
  /// its place among them as [dragIndex], and a handle to drag it by.
  Widget _row(PlaybackQueue queue, Sermon sermon, int at, {int? dragIndex}) {
    final mine = dragIndex != null;
    return Dismissible(
      key: ValueKey('queue-${sermon.id}'),
      direction: DismissDirection.endToStart,
      background: const _RemoveBackground(),
      onDismissed: (_) => _remove(sermon),
      child: _QueueRow(
        sermon: sermon,
        onTap: () => unawaited(_audio.skipToQueueItem(at)),
        onLongPress: () => unawaited(_options(sermon)),
        actions: {
          if (!mine)
            const CustomSemanticsAction(label: 'Play next'): () =>
                _playNext(sermon),
          if (mine && dragIndex > 0)
            const CustomSemanticsAction(label: 'Move to top'): () =>
                _moveUp(sermon, toTop: true),
          if (mine && dragIndex < queue.queued - 1)
            const CustomSemanticsAction(label: 'Move to bottom'): () =>
                _moveUp(sermon, toTop: false),
          const CustomSemanticsAction(label: 'Remove from queue'): () =>
              _remove(sermon),
        },
        trailing: mine
            ? ReorderableDragStartListener(
                index: dragIndex,
                child: const _DragHandle(),
              )
            : null,
      ),
    );
  }
}

enum _QueueOption { next, top, bottom, remove }

/// The message playing: artwork, title, time left, Previous and Next.
class _NowPlaying extends ConsumerWidget {
  const _NowPlaying({required this.queue});

  final PlaybackQueue queue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = context.k;
    final audio = ref.read(audioPlayerServiceProvider);
    final sermon = queue.current;
    final position = ref.watch(positionProvider).valueOrNull ?? audio.position;
    final duration = ref.watch(durationProvider).valueOrNull ?? sermon.duration;
    final left = duration == null || duration <= position
        ? null
        : duration - position;
    final skips = queueSkips(
      queue: queue,
      position: position,
      onRestart: () => unawaited(audio.skipToPrevious()),
      onPrevious: () => unawaited(audio.skipToPrevious()),
      onNext: () => unawaited(audio.skipToNext()),
    );
    return KCard(
      padding: const EdgeInsets.all(KSpace.xl),
      child: Row(
        children: [
          KThumbnail(image: messageArtwork(sermon)),
          const SizedBox(width: KSpace.xl),
          Expanded(
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'NOW PLAYING',
                    style: KharisText.overline.copyWith(color: k.primaryText),
                  ),
                  Text(
                    sermon.title,
                    key: const Key('queue-now-playing'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KharisText.itemTitle.copyWith(color: k.text),
                  ),
                  if (left != null)
                    Text(
                      timeLeftLabel(left),
                      style: KharisText.meta.copyWith(color: k.muted),
                    ),
                ],
              ),
            ),
          ),
          KIconButton(
            key: const Key('queue-previous'),
            icon: KIcons.rewind,
            label: 'Previous message',
            onPressed: skips.previous,
          ),
          // The double chevron, mirrored to point forward.
          Transform.flip(
            flipX: true,
            child: KIconButton(
              key: const Key('queue-next'),
              icon: KIcons.rewind,
              label: 'Next message',
              onPressed: skips.next,
            ),
          ),
        ],
      ),
    );
  }
}

/// One message in the queue: 52 tall, 40 artwork, a one-line title and its
/// length, time left or (in the history) how far it got.
class _QueueRow extends ConsumerWidget {
  const _QueueRow({
    super.key,
    required this.sermon,
    this.history = false,
    this.onTap,
    this.onLongPress,
    this.actions = const {},
    this.trailing,
  });

  static const double _height = 52;

  final Sermon sermon;
  final bool history;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Map<CustomSemanticsAction, VoidCallback> actions;
  final Widget? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = context.k;
    final listening = ref.watch(listeningProgressProvider(sermon));
    final meta = history
        ? switch (listening) {
            Finished() => 'Finished',
            InProgress(:final position) =>
              'Stopped at ${_clock(position)}, tap to carry on',
            NotStarted() => messageLength(sermon.duration),
          }
        : switch (listening) {
            InProgress(remaining: final left?) => timeLeftLabel(left),
            _ => messageLength(sermon.duration),
          };
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _height),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: KSpace.sm),
        child: Row(
          children: [
            KThumbnail(image: messageArtwork(sermon)),
            const SizedBox(width: KSpace.xl),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    sermon.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KharisText.itemTitle.copyWith(color: k.text),
                  ),
                  if (meta != null)
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KharisText.meta.copyWith(color: k.muted),
                    ),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
    return MergeSemantics(
      child: Semantics(
        button: onTap != null,
        customSemanticsActions: actions.isEmpty ? null : actions,
        child: InkWell(onTap: onTap, onLongPress: onLongPress, child: row),
      ),
    );
  }

  /// "4:05", or "1:02:05" past the hour.
  static String _clock(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final h = d.inHours;
    final m = d.inMinutes % 60;
    final s = two(d.inSeconds % 60);
    return h > 0 ? '$h:${two(m)}:$s' : '$m:$s';
  }
}

/// Three short bars: drag the row by them.
class _DragHandle extends StatelessWidget {
  const _DragHandle();

  @override
  Widget build(BuildContext context) {
    final color = context.k.muted;
    return ExcludeSemantics(
      child: SizedBox(
        width: KSize.touchMin,
        height: KSize.touchMin,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 3; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 1.5),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: const BorderRadius.all(Radius.circular(1)),
                    ),
                    child: const SizedBox(width: 16, height: 2),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What shows behind a row swiped away.
class _RemoveBackground extends StatelessWidget {
  const _RemoveBackground();

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return ColoredBox(
      color: k.line,
      child: Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.only(right: KSpace.x3),
          child: Text('Remove', style: KharisText.meta.copyWith(color: k.text)),
        ),
      ),
    );
  }
}

/// Autoplay: whether a related message plays once the queue runs out.
class _AutoplayCard extends StatelessWidget {
  const _AutoplayCard({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return KCard(
      child: Row(
        children: [
          Expanded(
            child: ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Autoplay',
                    style: KharisText.itemTitle.copyWith(color: k.text),
                  ),
                  Text(
                    'Plays a related message when the queue ends.',
                    style: KharisText.meta.copyWith(color: k.muted),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: KSpace.xl),
          KSwitch(
            key: const Key('queue-autoplay'),
            value: value,
            onChanged: onChanged,
            semanticLabel:
                'Autoplay. Plays a related message when the queue ends.',
          ),
        ],
      ),
    );
  }
}
