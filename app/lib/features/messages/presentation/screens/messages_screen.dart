import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:kharis_app/features/home/presentation/widgets/home_continue_listening.dart';
import 'package:kharis_app/features/player/presentation/playback_launcher.dart';
import 'package:kharis_app/features/player/presentation/widgets/download_button.dart';
import 'package:kharis_app/features/playlists/presentation/widgets/add_to_playlist_sheet.dart';
import 'package:kharis_app/features/playlists/presentation/widgets/playlist_name_dialog.dart';
import 'package:kharis_app/features/playlists/providers/playlist_providers.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/auth_provider.dart';
import 'package:kharis_app/shared/providers/downloads_provider.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import '../message_list.dart';
import 'downloads_screen.dart';

/// The landing page's tabs. Books shows only once a message carries a
/// passage.
enum MessagesTab {
  forYou('For you'),
  books('Books'),
  themes('Themes'),
  series('Series'),
  downloads('Downloads');

  const MessagesTab(this.label);

  final String label;
}

/// A tab for Messages to switch to, asked for from elsewhere: `/downloads`
/// (More's Downloads tile, a downloaded message's tick) lands on Messages'
/// Downloads tab, so there is one Downloads place, with the tabs around it.
/// Messages takes the request and clears it.
final messagesTabRequestProvider = StateProvider<MessagesTab?>((ref) => null);

/// Recommendations shown under "Recommended for you".
const _recommendedCount = 5;

/// The newest series' latest message with its part number, or, when no
/// message is in a series, the newest message. Null for an empty library.
({Sermon sermon, int? part})? featuredMessage(List<Sermon> sermons) {
  if (sermons.isEmpty) return null;
  final newest = newestFirst(sermons);
  for (final s in newest) {
    final series = s.series;
    if (series == null || series.isEmpty) continue;
    final parts = seriesParts(sermons, series);
    return (sermon: s, part: parts.indexOf(s) + 1);
  }
  return (sermon: newest.first, part: null);
}

/// Up to [_recommendedCount] messages like [played]: the rest of its series
/// first (in order), then its theme, newest first. Never [played] itself or
/// anything in [exclude].
List<Sermon> recommendedFor(
  Sermon played,
  List<Sermon> sermons, {
  Set<String> exclude = const {},
}) {
  final skip = {played.id, ...exclude};
  final out = <Sermon>[];
  final series = played.series;
  if (series != null && series.isNotEmpty) {
    out.addAll(seriesParts(sermons, series).where((s) => skip.add(s.id)));
  }
  final topic = sermonTopic(played);
  out.addAll(
    newestFirst(
      sermons.where((s) => sermonTopic(s) == topic),
    ).where((s) => skip.add(s.id)),
  );
  return out.take(_recommendedCount).toList();
}

class MessagesScreen extends ConsumerStatefulWidget {
  const MessagesScreen({super.key});

  @override
  ConsumerState<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends ConsumerState<MessagesScreen> {
  MessagesTab _tab = MessagesTab.forYou;

  @override
  void initState() {
    super.initState();
    final asked = ref.read(messagesTabRequestProvider);
    if (asked != null) {
      _tab = asked;
      _clearRequest();
    }
  }

  void _clearRequest() => scheduleMicrotask(() {
    if (mounted) ref.read(messagesTabRequestProvider.notifier).state = null;
  });

  @override
  Widget build(BuildContext context) {
    ref.listen<MessagesTab?>(messagesTabRequestProvider, (_, asked) {
      if (asked == null) return;
      setState(() => _tab = asked);
      _clearRequest();
    });
    final hasBooks = ref.watch(
      messageBooksProvider.select((b) => b.isNotEmpty),
    );
    final tabs = [
      for (final t in MessagesTab.values)
        if (t != MessagesTab.books || hasBooks) t,
    ];
    final tab = tabs.contains(_tab) ? _tab : MessagesTab.forYou;
    final library = ref.watch(sermonLibraryProvider);
    final bottom =
        KSize.contentBottomPad + MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: ref.read(sermonLibraryProvider.notifier).refresh,
          child: CustomScrollView(
            key: const PageStorageKey('messages-scroll'),
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // The same space above the title as Bible, Give and More.
              const SliverToBoxAdapter(child: SizedBox(height: KSpace.md)),
              SliverToBoxAdapter(
                child: KScreenHeader(
                  title: 'Messages',
                  actions: [
                    KIconButton(
                      key: const Key('messages-search'),
                      icon: KIcons.search,
                      label: 'Search messages',
                      onPressed: () => context.push('/messages/search'),
                    ),
                    KIconButton(
                      key: const Key('messages-filter'),
                      icon: KIcons.filter,
                      label: 'Filter messages',
                      onPressed: () =>
                          context.push('/messages/search?filters=1'),
                    ),
                  ],
                ),
              ),
              SliverToBoxAdapter(
                child: KTabs(
                  key: const Key('messages-tabs'),
                  tabs: [for (final t in tabs) t.label],
                  currentIndex: tabs.indexOf(tab),
                  onChanged: (i) => setState(() => _tab = tabs[i]),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: KSpace.section)),
              if (library.sermons.isEmpty &&
                  !library.loaded &&
                  tab != MessagesTab.downloads)
                const _Skeleton()
              else if (library.sermons.isEmpty &&
                  library.offline &&
                  tab != MessagesTab.downloads)
                SliverToBoxAdapter(
                  child: KErrorState(
                    message:
                        'Couldn\u2019t load messages. Check your '
                        'connection and try again.',
                    onRetry: ref.read(sermonLibraryProvider.notifier).refresh,
                  ),
                )
              else
                ...switch (tab) {
                  MessagesTab.forYou => [
                    _ForYou(
                      onDownloads: () =>
                          setState(() => _tab = MessagesTab.downloads),
                    ),
                  ],
                  MessagesTab.books => const [_Books()],
                  MessagesTab.themes => const [_Themes()],
                  MessagesTab.series => const [_Series()],
                  MessagesTab.downloads => const [DownloadsList()],
                },
              if (library.hydrationFailed && tab != MessagesTab.downloads)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: KSpace.section),
                    child: KErrorState(
                      key: const Key('messages-hydration-failed'),
                      message: 'Some older messages haven\u2019t loaded.',
                      onRetry: ref
                          .read(sermonLibraryProvider.notifier)
                          .retryHydration,
                    ),
                  ),
                ),
              SliverPadding(padding: EdgeInsets.only(bottom: bottom)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.gutter),
      sliver: SliverList.list(
        children: [
          const KSkeleton(height: KSize.hero, radius: KRadius.card),
          for (var i = 0; i < 4; i++) ...[
            const SizedBox(height: KSpace.lg),
            const KSkeleton(height: KSize.listRow),
          ],
        ],
      ),
    );
  }
}

/// Stacks [children] as box slivers with section gaps, each inside the
/// screen gutters except a [_FullBleed] one, which runs edge to edge.
class _Sections extends StatelessWidget {
  const _Sections(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SliverList.list(
      children: [
        for (final (i, child) in children.indexed) ...[
          if (i > 0) const SizedBox(height: KSpace.section),
          if (child is _FullBleed)
            child
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: KSpace.gutter),
              child: child,
            ),
        ],
      ],
    );
  }
}

/// A section of [_Sections] that is not inset by the gutters, so a carousel
/// can scroll under the screen edges.
class _FullBleed extends StatelessWidget {
  const _FullBleed({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

class _ForYou extends ConsumerWidget {
  const _ForYou({required this.onDownloads});

  /// Opens the Downloads tab, from the empty state.
  final VoidCallback onDownloads;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(sermonLibraryProvider);
    final sermons = ref.watch(sermonsProvider).valueOrNull ?? const <Sermon>[];
    final featured = featuredMessage(sermons);
    final recent = ref.watch(recentlyPlayedProvider);
    final lastPlayed = recent.isEmpty ? null : recent.first;
    final recommended = lastPlayed == null
        ? const <Sermon>[]
        : recommendedFor(
            lastPlayed,
            sermons,
            exclude: {for (final s in recent) s.id},
          );

    return _Sections([
      // Only once the archive has finished loading, came back empty, and
      // there is nothing to feature either (the hero reads a wider list).
      if (library.loaded && library.sermons.isEmpty && sermons.isEmpty)
        KEmptyState(
          key: const Key('messages-empty'),
          icon: KIcons.soundwave,
          title: 'No messages yet',
          hint: 'New messages show here as soon as they are online.',
          action: KButton(
            label: 'Your downloads',
            variant: KButtonVariant.outline,
            onPressed: onDownloads,
          ),
        ),
      if (featured != null) _Hero(featured.sermon, part: featured.part),
      const HomeContinueListening(),
      if (lastPlayed != null && recommended.isNotEmpty)
        _FullBleed(
          key: const Key('messages-recommended'),
          child: _Recommended(lastPlayed: lastPlayed, sermons: recommended),
        ),
      const _Collections(),
    ]);
  }
}

/// Width of a "Recommended for you" tile; the next one peeks in.
const double _recommendedTileWidth = 232;

/// "Recommended for you": messages like [lastPlayed] as a carousel of
/// 16:9 tiles with their length, each playing with the rest queued.
class _Recommended extends ConsumerWidget {
  const _Recommended({required this.lastPlayed, required this.sermons});

  final Sermon lastPlayed;
  final List<Sermon> sermons;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const KSectionHeader(title: 'Recommended for you'),
              Text(
                'Because you listened to ${lastPlayed.title}',
                style: KharisText.meta.copyWith(color: context.k.muted),
              ),
            ],
          ),
        ),
        const SizedBox(height: KSpace.xl),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: KSpace.gutter),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, s) in sermons.indexed) ...[
                if (i > 0) const SizedBox(width: KSpace.xl),
                SizedBox(
                  width: _recommendedTileWidth,
                  child: KMediaTile(
                    key: ValueKey(s.id),
                    title: s.title,
                    meta: s.speaker.trim().isEmpty ? null : s.speaker.trim(),
                    image: _tileArtwork(s),
                    duration: messageLength(s.duration),
                    aspect: KMediaAspect.video,
                    onTap: () => unawaited(
                      startPlayback(context, ref, s, queue: sermons),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// The artwork decoded at tile width, keeping its shape.
  static ImageProvider? _tileArtwork(Sermon sermon) {
    final url = sermon.artworkUrl?.trim();
    if (url == null || url.isEmpty) return null;
    return ResizeImage(
      CachedNetworkImageProvider(url),
      width: 3 * _recommendedTileWidth.round(),
      policy: ResizeImagePolicy.fit,
    );
  }
}

class _Hero extends ConsumerWidget {
  const _Hero(this.sermon, {this.part});

  final Sermon sermon;
  final int? part;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = sermon.hasAudio
        ? ref.watch(downloadStatusProvider(sermon.id))
        : null;
    final repository = ref.read(downloadsRepositoryProvider);
    ref.listen<DownloadStatus>(downloadStatusProvider(sermon.id), (_, next) {
      if (next is! DownloadFailed) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(DownloadButton.failureMessage(next.reason))),
      );
      repository.clearFailure(sermon.id);
    });
    final meta = [
      if (sermon.speaker.trim().isNotEmpty) sermon.speaker.trim(),
      ?messageLength(sermon.duration),
    ].join(' \u00b7 ');

    return KMessageHero(
      key: const Key('messages-hero'),
      title: sermon.title,
      badge: part == null ? null : 'New \u00b7 Part $part',
      meta: meta.isEmpty ? null : meta,
      image: messageArtwork(sermon, size: 3 * 390),
      listenKey: const Key('messages-hero-listen'),
      onListen: () => unawaited(startPlayback(context, ref, sermon)),
      downloadKey: const Key('messages-hero-download'),
      onDownload: switch (status) {
        null => null,
        Downloading() => () => repository.cancel(sermon.id),
        Downloaded() => () => context.go('/downloads'),
        _ => () => unawaited(repository.download(sermon)),
      },
      downloadState: switch (status) {
        Downloading() => KMessageDownloadState.downloading,
        Downloaded() => KMessageDownloadState.done,
        _ => KMessageDownloadState.idle,
      },
      downloadProgress: status is Downloading ? status.fraction : null,
      downloadLabel: switch (status) {
        Downloading() => 'Cancel download',
        Downloaded() => 'Downloaded',
        _ => 'Download',
      },
      addToCollectionKey: const Key('messages-hero-collect'),
      onAddToCollection: () => unawaited(
        showAddToPlaylistSheet(
          context,
          sermonId: sermon.id,
          sermonTitle: sermon.title,
        ),
      ),
    );
  }
}

class _Collections extends ConsumerWidget {
  const _Collections();

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(playlistRepositoryProvider);
    if (!repo.hasUser) {
      ref.read(anonymousSignInProvider).ensure();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Still signing you in. Try again in a moment.'),
        ),
      );
      return;
    }
    final name = await showPlaylistNameDialog(context, title: 'New collection');
    if (name == null || !context.mounted) return;
    final id = repo.create(name);
    unawaited(context.push('/playlists/$id'));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider).valueOrNull;
    if (playlists == null) return const SizedBox.shrink();
    // Hearted messages sit at the top of the collections; More no longer
    // has a Favourites tile.
    final favourites =
        ref.watch(favoritesProvider).valueOrNull?.sermonIds.length ?? 0;

    return Column(
      key: const Key('messages-collections'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KSectionHeader(
          title: 'Your collections',
          actionLabel: '+ New',
          onAction: () => unawaited(_create(context, ref)),
        ),
        if (playlists.isEmpty && favourites == 0)
          Text(
            'Group messages you want to come back to.',
            style: KharisText.meta.copyWith(color: context.k.muted),
          )
        else
          KListGroup(
            children: [
              if (favourites > 0)
                KListRow(
                  key: const ValueKey('collection-favourites'),
                  title: 'Favourites',
                  meta: favourites == 1 ? '1 message' : '$favourites messages',
                  leading: const KIconTile(KIcons.heart),
                  showChevron: true,
                  onTap: () => context.push('/favorites'),
                ),
              for (final p in playlists)
                KListRow(
                  key: ValueKey('collection-${p.id}'),
                  title: p.name,
                  meta: p.sermonIds.length == 1
                      ? '1 message'
                      : '${p.sermonIds.length} messages',
                  leading: const KIconTile(KIcons.collection),
                  showChevron: true,
                  onTap: () => context.push('/playlists/${p.id}'),
                ),
            ],
          ),
      ],
    );
  }
}

/// A list of named groups (books, themes, series), each opening its
/// messages.
class _GroupList extends StatelessWidget {
  const _GroupList({
    required this.groups,
    required this.listKey,
    this.artwork = false,
  });

  final List<({String name, List<Sermon> sermons})> groups;

  /// Leads each row with its newest message's artwork.
  final bool artwork;
  final Key listKey;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.gutter),
      sliver: KSliverListGroup(
        key: listKey,
        itemCount: groups.length,
        itemBuilder: (context, i) {
          final g = groups[i];
          final count = g.sermons.length == 1
              ? '1 message'
              : '${g.sermons.length} messages';
          return KListRow(
            key: ValueKey('group-${g.name}'),
            title: g.name,
            meta: count,
            leading: artwork
                ? KThumbnail(image: messageArtwork(g.sermons.last))
                : null,
            showChevron: true,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    MessageListScreen(title: g.name, sermons: g.sermons),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Books extends ConsumerWidget {
  const _Books();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final books = ref.watch(messageBooksProvider);
    return _GroupList(
      listKey: const Key('messages-books'),
      groups: [for (final b in books) (name: b.name, sermons: b.sermons)],
    );
  }
}

class _Themes extends ConsumerWidget {
  const _Themes();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sermons = ref.watch(sermonsProvider).valueOrNull ?? const <Sermon>[];
    final labels = ref.watch(categoryLabelsProvider);
    final byTopic = <String, List<Sermon>>{};
    for (final s in sermons) {
      (byTopic[sermonTopic(s)] ??= []).add(s);
    }
    return _GroupList(
      listKey: const Key('messages-themes'),
      groups: [
        for (final label in labels)
          if (byTopic[label] case final list?)
            (name: label, sermons: newestFirst(list)),
      ],
    );
  }
}

class _Series extends ConsumerWidget {
  const _Series();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sermons = ref.watch(sermonsProvider).valueOrNull ?? const <Sermon>[];
    final series = ref.watch(seriesListProvider);
    return _GroupList(
      listKey: const Key('messages-series'),
      groups: [
        for (final s in series)
          (name: s.name, sermons: seriesParts(sermons, s.name)),
      ],
      artwork: true,
    );
  }
}
