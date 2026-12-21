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
/// Previous, Next and the time left; Up next, where a row plays when tapped,
/// drags by its handle, swipes away, and on a long press (or as screen-reader
/// actions) moves to the top or bottom or comes off the queue; Clear, which
/// asks first; and the Autoplay switch.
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

  AudioPlayerService get _audio => ref.read(audioPlayerServiceProvider);

  PlaybackQueue? get _queue =>
      _edited ?? ref.read(playbackQueueProvider).valueOrNull;

  void _edit(PlaybackQueue edited, Future<void> Function() apply) {
    setState(() => _edited = edited);
    unawaited(apply());
  }

  void _moveUp(Sermon sermon, {required bool toTop}) {
    final queue = _queue;
    if (queue == null) return;
    final from = queue.items.indexWhere((s) => s.id == sermon.id);
    if (from <= queue.index) return;
    final to = toTop ? queue.index + 1 : queue.items.length - 1;
    if (from == to) return;
    _edit(queue.move(from, to), () => _audio.moveInQueue(from, to));
  }

  void _remove(Sermon sermon) {
    final queue = _queue;
    if (queue == null) return;
    final at = queue.items.indexWhere((s) => s.id == sermon.id);
    if (at <= queue.index) return;
    _edit(queue.removeAt(at), () => _audio.removeFromQueue(at));
  }

  /// A drag in Up next from row [from] to row [target].
  void _reorder(int from, int target) {
    final queue = _queue;
    if (queue == null || target == from) return;
    final base = queue.index + 1;
    _edit(
      queue.move(base + from, base + target),
      () => _audio.moveInQueue(base + from, base + target),
    );
  }

  Future<void> _clear(int count) async {
    final confirmed = await showConfirmSheet(
      context,
      title: 'Clear Up next?',
      message: count == 1
          ? 'The message after this one comes off the queue. '
                "What's playing carries on."
          : 'The $count messages after this one come off the queue. '
                "What's playing carries on.",
      confirmLabel: 'Clear Up next',
    );
    final queue = _queue;
    if (!confirmed || !mounted || queue == null) return;
    _edit(queue.clearUpNext(), _audio.clearUpNext);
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
            if (at > queue.index + 1)
              KListRow(
                key: const Key('queue-move-top'),
                title: 'Move to top',
                leading: KIcon(KIcons.chevronUp, color: k.muted),
                onTap: () => pick(_QueueOption.top),
              ),
            if (at < queue.items.length - 1)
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
    final upNext = queue.upNext;
    final autoplay = ref.watch(autoplayProvider).valueOrNull ?? true;

    return CustomScrollView(
      shrinkWrap: true,
      slivers: [
        if (played.isNotEmpty) SliverToBoxAdapter(child: _history(played)),
        SliverToBoxAdapter(child: _NowPlaying(queue: queue)),
        SliverToBoxAdapter(child: _upNextHeader(upNext.length)),
        if (upNext.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: KSpace.x3),
              child: Text(
                'Nothing after this message. Find one in Messages and choose '
                'Play next or Add to queue from its menu.',
                key: const Key('queue-empty'),
                style: KharisText.meta.copyWith(color: k.muted),
              ),
            ),
          )
        else
          SliverReorderableList(
            itemCount: upNext.length,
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
            itemBuilder: (context, i) => _upNextRow(queue, upNext[i], i),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: KSpace.md),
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

  Widget _upNextHeader(int count) {
    final k = context.k;
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.x3, bottom: KSpace.xs),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                count == 0 ? 'UP NEXT' : 'UP NEXT · $count',
                style: KharisText.overline.copyWith(color: k.muted),
              ),
            ),
          ),
          if (count > 0)
            KTextLink(
              key: const Key('queue-clear'),
              label: 'Clear',
              semanticLabel: 'Clear Up next',
              onTap: () => unawaited(_clear(count)),
            ),
        ],
      ),
    );
  }

  Widget _upNextRow(PlaybackQueue queue, Sermon sermon, int i) {
    final at = queue.index + 1 + i;
    final last = queue.items.length - 1;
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
          if (i > 0)
            const CustomSemanticsAction(label: 'Move to top'): () =>
                _moveUp(sermon, toTop: true),
          if (at < last)
            const CustomSemanticsAction(label: 'Move to bottom'): () =>
                _moveUp(sermon, toTop: false),
          const CustomSemanticsAction(label: 'Remove from queue'): () =>
              _remove(sermon),
        },
        trailing: ReorderableDragStartListener(
          index: i,
          child: const _DragHandle(),
        ),
      ),
    );
  }
}

enum _QueueOption { top, bottom, remove }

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

/// Autoplay: whether the next message starts when one ends.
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
                    'Starts the next message when one ends.',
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
            semanticLabel: 'Autoplay. Starts the next message when one ends.',
          ),
        ],
      ),
    );
  }
}
