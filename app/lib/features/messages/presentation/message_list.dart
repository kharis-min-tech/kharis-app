import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:kharis_app/core/constants/bible_books.dart';
import 'package:kharis_app/features/home/data/bible_reference.dart';
import 'package:kharis_app/features/home/data/bible_repository.dart';
import 'package:kharis_app/features/messages/presentation/widgets/message_menu.dart';
import 'package:kharis_app/features/player/data/playback_history.dart';
import 'package:kharis_app/features/player/presentation/playback_launcher.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

/// A message's artwork at row size, or null for the placeholder.
ImageProvider? messageArtwork(Sermon sermon, {int size = 3 * 56}) {
  final url = sermon.artworkUrl?.trim();
  if (url == null || url.isEmpty) return null;
  return ResizeImage(
    CachedNetworkImageProvider(url),
    width: size,
    height: size,
  );
}

/// "12 Oct 2026 · 48 min"; either part alone when the other is missing,
/// null when both are. The speaker is left out: nearly every message is by
/// the same one. [length] replaces the message's own ("28 min left").
String? messageMeta(Sermon sermon, {String? length}) {
  final parts = [
    if (sermon.publishedAt != null)
      DateFormat('d MMM y').format(sermon.publishedAt!),
    ?length ?? messageLength(sermon.duration),
  ];
  return parts.isEmpty ? null : parts.join(' \u00b7 ');
}

/// "48 min", or null when the length is unknown.
String? messageLength(Duration? duration) {
  if (duration == null || duration <= Duration.zero) return null;
  final minutes = (duration.inSeconds / 60).round();
  return '${minutes < 1 ? 1 : minutes} min';
}

/// "28 min left", "1 h 5 min left", "Under 1 min left".
String timeLeftLabel(Duration remaining) {
  final minutes = (remaining.inSeconds / 60).ceil();
  if (remaining.inSeconds < 60) return 'Under 1 min left';
  if (minutes < 60) return '$minutes min left';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m == 0 ? '$h h left' : '$h h $m min left';
}

/// The first passage the message is preached from, for its badge.
String? messagePassage(Sermon sermon) {
  for (final p in sermon.passages) {
    if (p.trim().isNotEmpty) return p.trim();
  }
  return null;
}

/// The Bible books (USFM codes) [sermon]'s passages name, each once.
Set<String> messageBooks(Sermon sermon, BibleIndex canon) => {
  for (final passage in sermon.passages)
    for (final at in parseReadingReferences(passage, canon)) at.usfm,
};

/// One Bible book that messages are preached from.
typedef MessageBook = ({String usfm, String name, List<Sermon> sermons});

/// Books named by the library's passages, in canonical order, each with its
/// messages newest first. Empty while no message carries a passage.
final messageBooksProvider = Provider<List<MessageBook>>((ref) {
  final sermons = ref.watch(sermonsProvider).valueOrNull ?? const <Sermon>[];
  final canon = BibleIndex.bundled();
  final byBook = <String, List<Sermon>>{};
  for (final s in sermons) {
    if (s.passages.isEmpty) continue;
    for (final usfm in messageBooks(s, canon)) {
      (byBook[usfm] ??= []).add(s);
    }
  }
  return [
    for (final b in kCanonBooks)
      if (byBook[b.usfm] case final list?)
        (usfm: b.usfm, name: b.name, sermons: newestFirst(list)),
  ];
});

/// [sermons] sorted newest first; undated messages last.
List<Sermon> newestFirst(Iterable<Sermon> sermons) => sermons.toList()
  ..sort(
    (a, b) =>
        (b.publishedAt ?? DateTime(0)).compareTo(a.publishedAt ?? DateTime(0)),
  );

/// The messages of one series in preaching order, part 1 first.
List<Sermon> seriesParts(Iterable<Sermon> sermons, String series) =>
    newestFirst(sermons.where((s) => s.series == series)).reversed.toList();

/// What a collection page lists: one series, one speaker or one theme.
enum MessageCollectionKind { series, speaker, topic }

/// One series, speaker or theme, as a route: `/messages/collection?series=…`
/// (or `speaker=` / `topic=`). The player's Explore links open it inside the
/// Messages tab, so Back lands on Messages.
typedef MessageCollection = ({MessageCollectionKind kind, String name});

/// The Messages-tab location that lists [collection].
String messageCollectionLocation(MessageCollection collection) => Uri(
  path: '/messages/collection',
  queryParameters: {collection.kind.name: collection.name},
).toString();

/// The collection a `/messages/collection` route's [query] names; null when
/// it names none.
MessageCollection? messageCollectionFrom(Map<String, String> query) {
  for (final kind in MessageCollectionKind.values) {
    final name = query[kind.name]?.trim() ?? '';
    if (name.isNotEmpty) return (kind: kind, name: name);
  }
  return null;
}

/// The messages in [collection], in the order its page shows them: a series
/// part 1 first, a speaker or theme newest first.
List<Sermon> collectionMessages(
  Iterable<Sermon> sermons,
  MessageCollection collection,
) => switch (collection.kind) {
  MessageCollectionKind.series => seriesParts(sermons, collection.name),
  MessageCollectionKind.speaker => newestFirst(
    sermons.where((s) => s.speaker.trim() == collection.name),
  ),
  MessageCollectionKind.topic => newestFirst(
    sermons.where((s) => sermonTopic(s) == collection.name),
  ),
};

/// The page of one series, speaker or theme: the same list Messages' Series
/// and Themes tabs open.
class MessageCollectionScreen extends ConsumerWidget {
  const MessageCollectionScreen({super.key, required this.collection});

  final MessageCollection collection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sermons = ref.watch(sermonsProvider).valueOrNull ?? const <Sermon>[];
    return MessageListScreen(
      title: collection.name,
      sermons: collectionMessages(sermons, collection),
    );
  }
}

/// One message as a row of a list: tapping plays it. Its ⋯, or a long press,
/// opens [showMessageMenu].
class MessageRow extends ConsumerWidget {
  const MessageRow({
    super.key,
    required this.sermon,
    this.queue,
    this.queueTitle,
    this.trailingLabel,
    this.trailing,
    this.onPlay,
  });

  final Sermon sermon;

  /// Told when a tap plays the message, before it does.
  final VoidCallback? onPlay;

  /// The list the row is in, when the rest of it should play next, and its
  /// name. Null plays the rest of the message's series instead.
  final List<Sermon>? queue;
  final String? queueTitle;

  /// Overrides the length or time left, for example with a file size.
  final String? trailingLabel;

  /// A control in place of the ⋯, such as a remove button. The menu is then
  /// on a long press only.
  final Widget? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listening = ref.watch(listeningProgressProvider(sermon));
    final fraction = listening is InProgress ? listening.fraction : null;
    final left = listening is InProgress ? listening.remaining : null;
    return KMessageRow(
      title: sermon.title,
      meta: messageMeta(
        sermon,
        length:
            trailingLabel ??
            switch (listening) {
              Finished() => 'Finished',
              _ when left != null => timeLeftLabel(left),
              _ => null,
            },
      ),
      badge: messagePassage(sermon),
      trailing: trailing,
      image: messageArtwork(sermon),
      progress: fraction,
      progressLabel: fraction == null
          ? null
          : '${(fraction * 100).round()}% listened',
      onTap: () {
        onPlay?.call();
        unawaited(
          startPlayback(context, ref, sermon, queue: queue, title: queueTitle),
        );
      },
      onMore: () => unawaited(showMessageMenu(context, sermon)),
      moreLabel: 'More for ${sermon.title}',
    );
  }
}

/// A pushed list of messages: a book's, a theme's or a series' parts.
class MessageListScreen extends StatelessWidget {
  const MessageListScreen({
    super.key,
    required this.title,
    required this.sermons,
  });

  final String title;
  final List<Sermon> sermons;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: KScreenHeader(title: title)),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                KSpace.gutter,
                KSpace.lg,
                KSpace.gutter,
                KSize.contentBottomPad + MediaQuery.paddingOf(context).bottom,
              ),
              sliver: KSliverListGroup(
                itemCount: sermons.length,
                itemBuilder: (context, i) => MessageRow(
                  key: ValueKey(sermons[i].id),
                  sermon: sermons[i],
                  queue: sermons,
                  queueTitle: title,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
