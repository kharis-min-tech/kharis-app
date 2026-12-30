import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/features/messages/presentation/message_list.dart'
    show messageMeta;
import 'package:kharis_app/features/player/data/playback_history.dart';
import 'package:kharis_app/features/player/data/related_messages.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/shared/widgets/artwork_image.dart';
import 'package:kharis_app/ui/components/components.dart';

/// "You might also like" for a message, from the loaded library only and
/// without anything already finished; empty while the library loads. Cached
/// per message so playback ticks never re-rank.
final relatedMessagesProvider = Provider.autoDispose
    .family<List<Sermon>, Sermon>((ref, sermon) {
      final library =
          ref.watch(sermonsProvider).valueOrNull ?? const <Sermon>[];
      final history = ref.watch(playbackHistoryProvider);
      return relatedMessages(
        sermon,
        library,
        skip: (s) => history.progressOf(s) is Finished,
      );
    });

/// The part of a message's series that follows it, if there is one.
final nextInSeriesProvider = Provider.autoDispose.family<Sermon?, Sermon>(
  (ref, sermon) => nextInSeries(
    sermon,
    ref.watch(sermonsProvider).valueOrNull ?? const <Sermon>[],
  ),
);

/// The speaker of more than half the library, or null. A link to "more from"
/// them would only open the library again.
final mainSpeakerProvider = Provider<String?>((ref) {
  final library = ref.watch(sermonsProvider).valueOrNull ?? const <Sermon>[];
  final counts = <String, int>{};
  for (final s in library) {
    final speaker = s.speaker.trim();
    if (speaker.isEmpty) continue;
    final count = counts[speaker] = (counts[speaker] ?? 0) + 1;
    if (count * 2 > library.length) return speaker;
  }
  return null;
});

/// A card under the player holding the suggestions, apart from playback.
class PlayerDiscoveryPanel extends StatelessWidget {
  const PlayerDiscoveryPanel({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.gutter),
      child: KCard(
        padding: const EdgeInsets.symmetric(vertical: KSpace.x3),
        // Rows and links inside draw their ink on the card.
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );
  }
}

/// A discovery panel's heading, inset like the rows beneath it.
class _PanelHeading extends StatelessWidget {
  const _PanelHeading(this.text, {this.action, this.onAction});

  final String text;

  /// A link at the right ("See all"), shown with [onAction].
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.x3),
      child: KSectionHeader(
        title: text,
        actionLabel: onAction == null ? null : action,
        onAction: onAction,
      ),
    );
  }
}

/// The artwork of [sermon] as a list row's leading thumbnail.
class _RowArtwork extends StatelessWidget {
  const _RowArtwork(this.sermon);

  final Sermon sermon;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: KSize.thumb,
      child: ArtworkImage(
        url: sermon.artworkUrl,
        gradientIndex: sermon.artworkColor ?? 0,
        radius: KRadius.tile,
      ),
    );
  }
}

/// "About this message": when it was preached and how long it is, then the
/// description. Opened from the player's ⋯ menu.
class AboutMessage extends StatelessWidget {
  const AboutMessage({super.key, required this.sermon});

  final Sermon sermon;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final body = sermon.description?.trim() ?? '';
    final date = sermon.publishedAt;
    final length = sermon.duration;
    final meta = [
      if (sermon.speaker.trim().isNotEmpty) sermon.speaker.trim(),
      if (date != null) DateFormat('EEEE d MMMM y').format(date),
      if (length != null && length > Duration.zero)
        length.inHours > 0
            ? '${length.inHours}h ${length.inMinutes.remainder(60)}m'
            : '${length.inMinutes} min',
    ].join(' \u00b7 ');
    return Column(
      key: const Key('player-about'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(sermon.title, style: KharisText.itemTitle.copyWith(color: k.text)),
        if (meta.isNotEmpty) ...[
          const SizedBox(height: KSpace.xs),
          Text(meta, style: KharisText.meta.copyWith(color: k.muted)),
        ],
        if (body.isNotEmpty) ...[
          const SizedBox(height: KSpace.xl),
          Text(body, style: KharisText.body.copyWith(color: k.text)),
        ],
      ],
    );
  }
}

/// One row to more messages: where it leads.
typedef ExploreTile = ({String id, String label, VoidCallback onTap});

/// Rows that each open Messages already filtered (more from this series,
/// from this speaker, on this topic), in the About sheet.
class ExploreMessagesRow extends StatelessWidget {
  const ExploreMessagesRow({super.key, required this.tiles});

  final List<ExploreTile> tiles;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const Key('player-explore'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final tile in tiles)
          KListRow(
            key: Key('player-explore-${tile.id}'),
            title: tile.label,
            leading: const KIconTile(KIcons.collection),
            showChevron: true,
            onTap: tile.onTap,
          ),
      ],
    );
  }
}

/// Messages to play from under the player, as list rows under [title].
/// [nextPart], when it is one of them, says that it follows this one. The
/// caller hides it when [sermons] is empty.
class SuggestedMessages extends StatelessWidget {
  const SuggestedMessages({
    super.key,
    required this.title,
    required this.sermons,
    required this.onOpen,
    this.nextPart,
    this.onSeeAll,
  });

  final String title;
  final List<Sermon> sermons;
  final ValueChanged<Sermon> onOpen;
  final Sermon? nextPart;

  /// "See all" at the heading's right; null hides it.
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PanelHeading(title, action: 'See all', onAction: onSeeAll),
        for (final sermon in sermons) _row(sermon),
      ],
    );
  }

  Widget _row(Sermon sermon) {
    final meta = [
      if (sermon.id == nextPart?.id) 'Next in this series',
      ?messageMeta(sermon),
    ].join(' \u00b7 ');
    return Semantics(
      button: true,
      label: [sermon.title, if (meta.isNotEmpty) meta].join(', '),
      hint: 'Plays this message',
      onTap: () => onOpen(sermon),
      excludeSemantics: true,
      child: KListRow(
        title: sermon.title,
        meta: meta.isEmpty ? null : meta,
        leading: _RowArtwork(sermon),
        onTap: () => onOpen(sermon),
      ),
    );
  }
}
