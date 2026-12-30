import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/core/utils/share_sermon.dart';
import 'package:kharis_app/features/notes/data/note_timeline_key.dart';
import 'package:kharis_app/features/notes/data/notepad.dart' show noteMoments;
import 'package:kharis_app/features/friends/data/friend_models.dart';
import 'package:kharis_app/features/friends/presentation/widgets/send_to_friends_sheet.dart';
import 'package:kharis_app/features/friends/providers/friends_providers.dart';
import 'package:kharis_app/features/notes/presentation/widgets/sermon_notes_sheet.dart';
import 'package:kharis_app/features/player/data/first_hints.dart';
import 'package:kharis_app/features/player/data/sleep_timer.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_discovery.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_overlay_page.dart';
import 'package:kharis_app/features/player/presentation/widgets/queue_sheet.dart';
import 'package:kharis_app/features/player/presentation/widgets/sleep_timer_sheet.dart';
import 'package:kharis_app/features/player/presentation/widgets/transcript_sheet.dart';
import 'package:kharis_app/features/playlists/presentation/widgets/add_to_playlist_sheet.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/notes_provider.dart';
import 'package:kharis_app/shared/providers/transcript_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

/// The row of labelled player actions under the transport controls, each an
/// icon over its name: Notes · Transcript · Queue · Sleep · Share. The row
/// scrolls sideways when they do not fit.
///
/// Notes and Transcript open as pages over the player ([PlayerOverlayPage]),
/// with the mini player docked. Notes is [SermonNotesSheet] (the notepad,
/// with an Insert action that stamps the live position as a tappable
/// `[m:ss]`); a badge counts the moments marked in it. Transcript opens
/// [TranscriptSheet] and only shows up when the message has one. Queue opens
/// [QueueSheet] while listening (the queue is the audio engine's), and Sleep
/// the [SleepTimerSheet]; set, it is lit and names the time left. Share
/// opens the OS share sheet with the right link for the medium on screen
/// (see [sermonShareLink]); with Friends on, one sheet offers people first,
/// then the link.
///
/// Add to collection is in the top bar's ⋯ menu ([showPlayerMoreSheet]).
class PlayerActions extends ConsumerWidget {
  const PlayerActions({
    super.key,
    this.sermon,
    this.timeline,
    this.asVideo = false,
    this.positionOf,
  });

  /// The message on screen. Falls back to whatever the audio service is
  /// playing.
  final Sermon? sermon;

  /// The engine that owns playback on the hosting screen, handed through to
  /// [SermonNotesSheet] and [TranscriptSheet] so note capture, transcript
  /// follow-along and seeks drive the ACTIVE engine. Null means the audio
  /// service (the sheets' default).
  final NoteTimelineBinding? timeline;

  /// Whether the message is being watched, so Share hands out the video link.
  final bool asVideo;

  /// The active engine's position, read when Share is tapped so a video link
  /// starts where the member is.
  final Duration Function()? positionOf;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = sermon ?? ref.watch(currentSermonProvider);
    if (playing == null) return const SizedBox.shrink();
    final target = ref.watch(withTranscriptProvider(playing));
    final marked = [
      for (final note in ref.watch(
        sermonNotesProvider(NoteTimelineKey.of(target)),
      ))
        ...noteMoments(note),
    ].length;

    // Only what the member added: the rest of a series isn't news.
    final queued =
        ref.watch(playbackQueueProvider).valueOrNull?.yours.length ?? 0;

    final actions = Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _PlayerAction(
          key: const Key('player-action-notes'),
          icon: KIcons.note,
          label: 'Notes',
          count: marked,
          onTap: () => unawaited(
            PlayerOverlayPage.open(
              context,
              title: 'Notes',
              sermon: target,
              // An editor: a stray swipe must not close it.
              dismissible: false,
              child: SermonNotesSheet(
                sermon: target,
                timeline: timeline,
                page: true,
              ),
            ),
          ),
        ),
        if (target.hasTranscript)
          _PlayerAction(
            key: const Key('player-action-transcript'),
            icon: KIcons.scroll,
            label: 'Transcript',
            onTap: () {
              ref.read(firstHintsProvider).found(FirstHint.transcript);
              unawaited(
                PlayerOverlayPage.open(
                  context,
                  title: 'Transcript',
                  sermon: target,
                  child: TranscriptSheet(
                    sermon: target,
                    timeline: timeline,
                    page: true,
                  ),
                ),
              );
            },
          ),
        if (!asVideo)
          _PlayerAction(
            key: const Key('player-action-queue'),
            icon: KIcons.sort,
            label: 'Queue',
            count: queued,
            onTap: () => unawaited(QueueSheet.show(context)),
          ),
        // The timer stops the audio engine only.
        if (!asVideo) const _SleepAction(),
        _PlayerAction(
          key: const Key('player-action-share'),
          icon: KIcons.share,
          label: 'Share',
          onTap: () => sharePlayerMessage(
            context,
            ref,
            target,
            asVideo: asVideo,
            position: positionOf?.call(),
          ),
        ),
      ],
    );
    // Spread across the width; on a small phone or with large text, where
    // they need more, the row scrolls sideways (text never shrinks).
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: constraints.maxWidth),
          child: IntrinsicWidth(child: actions),
        ),
      ),
    );
  }
}

/// Shares [sermon] from the player or the mini player: with Friends on, one
/// sheet with people first, then the link; else the phone's share sheet.
void sharePlayerMessage(
  BuildContext context,
  WidgetRef ref,
  Sermon sermon, {
  bool asVideo = false,
  Duration? position,
}) {
  void shareLink() =>
      unawaited(shareSermon(sermon, asVideo: asVideo, position: position));
  if (!ref.read(friendsActiveProvider)) return shareLink();
  unawaited(
    _showShareSheet(
      context,
      sermon,
      link: sermonShareLink(sermon, asVideo: asVideo, position: position),
      shareLink: shareLink,
    ),
  );
}

/// Sleep: opens [SleepTimerSheet]. While the timer is set the moon is filled
/// and lit, and the name gives way to when it stops.
class _SleepAction extends ConsumerWidget {
  const _SleepAction();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ValueListenableBuilder<SleepTimerState>(
        valueListenable: ref.watch(sleepTimerProvider).state,
        builder: (context, state, _) {
          final left = state.remaining;
          final (label, spoken) = switch (state) {
            SleepTimerState(endOfMessage: true) => (
              'At end',
              'Sleep timer, stopping at the end of this message',
            ),
            _ when left != null => (
              '${(left.inSeconds / 60).ceil()} min',
              'Sleep timer, stopping in ${sleepTimeLabel(left)}',
            ),
            _ => ('Sleep', 'Sleep timer'),
          };
          return _PlayerAction(
            key: const Key('player-action-sleep'),
            icon: state.isOn ? KIcons.moonFilled : KIcons.moon,
            label: label,
            spoken: spoken,
            on: state.isOn,
            onTap: () => unawaited(SleepTimerSheet.show(context)),
          );
        },
      );
}

/// One labelled action: a 24 icon over its name, at least 64 wide so five
/// fit a 360-wide phone, with a count badge when [count] is above zero.
class _PlayerAction extends StatelessWidget {
  const _PlayerAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.count = 0,
    this.spoken,
    this.on = false,
  });

  static const double _minWidth = 64;

  final String icon;
  final String label;
  final VoidCallback onTap;
  final int count;

  /// What screen readers say instead of [label].
  final String? spoken;

  /// Lit, for something that is running.
  final bool on;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final color = on ? k.primaryText : k.text;
    return Semantics(
      button: true,
      label: spoken ?? (count > 0 ? '$label, $count' : label),
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: const BorderRadius.all(Radius.circular(KRadius.tile)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: _minWidth,
            minHeight: KSize.touchMin,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: KSpace.sm),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                KPop(
                  value: count,
                  when: (before, after) => after > before,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      KIcon(icon, color: color),
                      if (count > 0)
                        Positioned(
                          left: KSize.icon - KSpace.xs,
                          top: -KSpace.sm,
                          child: _CountBadge(count: count),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: KSpace.sm),
                Text(
                  label,
                  maxLines: 1,
                  style: KharisText.caption.copyWith(color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Container(
      key: const Key('player-action-count'),
      constraints: const BoxConstraints(minWidth: 18),
      height: 18,
      padding: const EdgeInsets.symmetric(horizontal: KSpace.xs),
      decoration: BoxDecoration(
        color: k.primary,
        borderRadius: const BorderRadius.all(Radius.circular(9)),
      ),
      alignment: Alignment.center,
      child: Text(
        count > 99 ? '99+' : '$count',
        style: KharisText.small.copyWith(color: k.onPrimary),
      ),
    );
  }
}

/// The one Share sheet, for when Friends is on: people first, then a link
/// for everyone else. A friend opens Send to friends with them ticked;
/// [shareLink] hands the link to the phone's own share sheet.
Future<void> _showShareSheet(
  BuildContext context,
  Sermon sermon, {
  required Uri link,
  required VoidCallback shareLink,
}) => showKBottomSheet<void>(
  context: context,
  title: 'Share',
  builder: (sheetContext) => _ShareSheet(
    onFriends: (picked) {
      Navigator.of(sheetContext).pop();
      unawaited(
        showSendToFriendsSheet(
          context,
          draft: ShareDraft.message(
            messageId: NoteTimelineKey.of(sermon).canonical,
            title: sermon.title,
            speaker: sermon.speaker.isEmpty ? null : sermon.speaker,
          ),
          preselected: picked,
        ),
      );
    },
    onLink: () {
      Navigator.of(sheetContext).pop();
      shareLink();
    },
    onCopy: () {
      Navigator.of(sheetContext).pop();
      unawaited(Clipboard.setData(ClipboardData(text: '$link')));
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Link copied')));
    },
  ),
);

class _ShareSheet extends ConsumerWidget {
  const _ShareSheet({
    required this.onFriends,
    required this.onLink,
    required this.onCopy,
  });

  /// Friends to start with ticked; empty opens the whole list.
  final ValueChanged<Set<String>> onFriends;
  final VoidCallback onLink;
  final VoidCallback onCopy;

  /// Friends shown before "More".
  static const int _shown = 6;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = context.k;
    final friends = ref.watch(friendsProvider);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          key: const Key('player-share-friends'),
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final f in friends.take(_shown))
                _Person(
                  key: Key('player-share-friend-${f.id}'),
                  name: f.name.trim().split(' ').first,
                  label: 'Send to ${f.name}',
                  avatar: KAvatar(initial: f.initial, size: KSize.button),
                  onTap: () => onFriends({f.id}),
                ),
              _Person(
                key: const Key('player-share-more'),
                name: friends.isEmpty ? 'Add friends' : 'More',
                label: friends.isEmpty ? 'Add friends' : 'More friends',
                avatar: SizedBox.square(
                  dimension: KSize.button,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: k.surface2,
                      shape: BoxShape.circle,
                    ),
                    child: const Center(child: KIcon(KIcons.plus)),
                  ),
                ),
                onTap: () => onFriends(const {}),
              ),
            ],
          ),
        ),
        const SizedBox(height: KSpace.x3),
        KListGroup(
          children: [
            KListRow(
              key: const Key('player-share-link'),
              title: 'Share a link',
              leading: const KIconTile(KIcons.share),
              showChevron: true,
              onTap: onLink,
            ),
            KListRow(
              key: const Key('player-share-copy'),
              title: 'Copy link',
              leading: const KIconTile(KIcons.copy),
              onTap: onCopy,
            ),
          ],
        ),
      ],
    );
  }
}

/// A person in the Share sheet: their initial over their first name.
class _Person extends StatelessWidget {
  const _Person({
    super.key,
    required this.name,
    required this.label,
    required this.avatar,
    required this.onTap,
  });

  final String name;

  /// What screen readers announce.
  final String label;
  final Widget avatar;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    onTap: onTap,
    excludeSemantics: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: const BorderRadius.all(Radius.circular(KRadius.tile)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: KSize.artwork),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: KSpace.sm,
            vertical: KSpace.sm,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              avatar,
              const SizedBox(height: KSpace.sm),
              Text(
                name,
                maxLines: 1,
                style: KharisText.caption.copyWith(color: context.k.text),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The player's ⋯ menu: About this message (with [explore], the ways to
/// more like it) and Add to collection.
Future<void> showPlayerMoreSheet(
  BuildContext context,
  Sermon sermon, {
  List<ExploreTile> explore = const [],
}) => showKBottomSheet<void>(
  context: context,
  title: sermon.title,
  builder: (sheetContext) => Builder(
    builder: (sheetContext) {
      final k = sheetContext.k;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KListRow(
            key: const Key('player-more-about'),
            title: 'About this message',
            leading: KIcon(KIcons.scroll, color: k.muted),
            showChevron: true,
            onTap: () {
              Navigator.of(sheetContext).pop();
              unawaited(showAboutMessageSheet(context, sermon, explore));
            },
          ),
          KListRow(
            key: const Key('player-more-collection'),
            title: 'Add to collection',
            leading: KIcon(KIcons.plus, color: k.muted),
            onTap: () {
              Navigator.of(sheetContext).pop();
              unawaited(
                showAddToPlaylistSheet(
                  context,
                  sermonId: sermon.id,
                  sermonTitle: sermon.title,
                ),
              );
            },
          ),
        ],
      );
    },
  ),
);

/// About this message, then more from its series, speaker and topic.
Future<void> showAboutMessageSheet(
  BuildContext context,
  Sermon sermon,
  List<ExploreTile> explore,
) => showKBottomSheet<void>(
  context: context,
  title: 'About this message',
  builder: (sheetContext) => ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.7,
    ),
    child: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AboutMessage(sermon: sermon),
          if (explore.isNotEmpty) ...[
            const SizedBox(height: KSpace.x3),
            ExploreMessagesRow(
              tiles: [
                for (final tile in explore)
                  (
                    id: tile.id,
                    label: tile.label,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      tile.onTap();
                    },
                  ),
              ],
            ),
          ],
        ],
      ),
    ),
  ),
);
