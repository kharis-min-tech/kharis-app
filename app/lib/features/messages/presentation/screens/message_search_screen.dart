import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:kharis_app/features/home/data/bible_repository.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/clock_provider.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import '../message_filters.dart';
import '../message_list.dart';
import '../widgets/message_filters_sheet.dart';

/// How results are ordered; a single choice in the Sort sheet.
enum SearchSort {
  relevant('Most relevant'),
  newest('Newest first'),
  oldest('Oldest first'),
  shortest('Shortest first');

  const SearchSort(this.label);

  final String label;
}

/// [query] with its last word finished from [opened], the message it found:
/// "what happe" becomes "what happens". Recent searches then hold words, not
/// wherever typing happened to stop.
String completedQuery(String query, Sermon opened) {
  final words = query.trim().split(RegExp(r'\s+'));
  final last = normaliseForSearch(words.last);
  if (last.isEmpty) return query.trim();
  final candidates = [
    for (final w
        in '${opened.title} ${opened.speaker} ${opened.series ?? ''}'.split(
          RegExp(r"[^\p{L}\p{N}'\u2019]+", unicode: true),
        ))
      if (normaliseForSearch(w).startsWith(last)) w.toLowerCase(),
  ];
  // Already a whole word, or found some other way (the description).
  if (candidates.isEmpty ||
      candidates.any((w) => normaliseForSearch(w) == last)) {
    return query.trim();
  }
  return [...words.take(words.length - 1), candidates.first].join(' ');
}

/// [results] in [sort] order; Most relevant keeps the order given.
List<Sermon> sortResults(List<Sermon> results, SearchSort sort) {
  int date(Sermon a, Sermon b) =>
      (a.publishedAt ?? DateTime(0)).compareTo(b.publishedAt ?? DateTime(0));
  Duration length(Sermon s) =>
      s.duration == null || s.duration! <= Duration.zero
      ? const Duration(days: 1)
      : s.duration!;
  return switch (sort) {
    SearchSort.relevant => results,
    SearchSort.newest => [...results]..sort((a, b) => date(b, a)),
    SearchSort.oldest => [...results]..sort(date),
    SearchSort.shortest => [
      ...results,
    ]..sort((a, b) => length(a).compareTo(length(b))),
  };
}

/// `/messages/search`: type to search the whole archive (titles, speakers,
/// passages), or pick filters alone. Before either, places to start: the last
/// few searches, ways to browse, and how long there is to listen. After, one
/// Filters button, each choice as a chip that comes off, and the results.
/// Opened from Messages' Filter button ([filtering]), the filters come up
/// first and the keyboard stays down.
class MessageSearchScreen extends ConsumerStatefulWidget {
  const MessageSearchScreen({super.key, this.filtering = false});

  final bool filtering;

  @override
  ConsumerState<MessageSearchScreen> createState() =>
      _MessageSearchScreenState();
}

class _MessageSearchScreenState extends ConsumerState<MessageSearchScreen> {
  late final TextEditingController _controller = TextEditingController(
    text: ref.read(sermonSearchProvider),
  );
  MessageFilters _filters = const MessageFilters();
  SearchSort _sort = SearchSort.relevant;
  final _canon = BibleIndex.bundled();

  @override
  void initState() {
    super.initState();
    if (widget.filtering) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openFilters());
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _setQuery(String query) {
    _controller.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    ref.read(sermonSearchProvider.notifier).state = query;
  }

  /// Keeps the search once it has led somewhere: submitted, or a result
  /// [opened]. Touching or scrolling the results is not enough.
  void _remember([Sermon? opened]) {
    final query = _controller.text;
    ref
        .read(recentSearchesProvider.notifier)
        .add(opened == null ? query : completedQuery(query, opened));
  }

  Future<void> _openSort() async {
    final chosen = await showKFilterSheet<SearchSort>(
      context: context,
      title: 'Sort',
      single: true,
      options: [
        for (final s in SearchSort.values)
          KFilterOption(value: s, label: _sortLabel(s)),
      ],
      selected: {_sort},
    );
    if (chosen == null || !mounted) return;
    setState(() => _sort = chosen.firstOrNull ?? SearchSort.relevant);
  }

  /// With nothing typed there is nothing to be relevant to: filters alone
  /// list newest first.
  String _sortLabel(SearchSort sort) =>
      sort == SearchSort.relevant && _controller.text.trim().isEmpty
      ? 'Newest first'
      : sort.label;

  Future<void> _openFilters([MessageFacet? first]) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final chosen = await showMessageFiltersSheet(
      context,
      filters: _filters,
      first: first,
    );
    if (chosen == null || !mounted) return;
    setState(() => _filters = chosen);
  }

  @override
  Widget build(BuildContext context) {
    final query = ref.watch(sermonSearchProvider).trim();
    final filtering = !_filters.isEmpty;
    final starting = query.isEmpty && !filtering;
    final now = ref.watch(clockProvider)();
    final results = starting
        ? const <Sermon>[]
        : sortResults([
            for (final s in ref.watch(filterSourceProvider))
              if (_filters.matches(s, canon: _canon, now: now)) s,
          ], _sort);
    final loading = query.isNotEmpty && ref.watch(searchLoadingProvider);
    final bottom =
        KSize.contentBottomPad + MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (query.isNotEmpty &&
                n.metrics.axis == Axis.vertical &&
                n.metrics.extentAfter < 600) {
              ref.read(remoteSearchProvider.notifier).loadMore();
            }
            return false;
          },
          child: CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              const SliverToBoxAdapter(child: KScreenHeader(title: 'Search')),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  KSpace.gutter,
                  KSpace.md,
                  KSpace.gutter,
                  KSpace.lg,
                ),
                sliver: SliverToBoxAdapter(
                  child: KSearchField(
                    key: const Key('search-field'),
                    hint: 'Titles, speakers, passages',
                    controller: _controller,
                    autofocus: !widget.filtering,
                    onChanged: (q) =>
                        ref.read(sermonSearchProvider.notifier).state = q,
                    onSubmitted: (_) => _remember(),
                    trailing: _controller.text.isEmpty
                        ? null
                        : KIconButton(
                            key: const Key('search-clear'),
                            icon: KIcons.close,
                            label: 'Clear search',
                            onPressed: () => setState(() => _setQuery('')),
                          ),
                  ),
                ),
              ),
              if (starting)
                _Start(
                  onSearch: (q) => setState(() => _setQuery(q)),
                  onBrowse: (f) => unawaited(_openFilters(f)),
                  onLength: (minutes) =>
                      setState(() => _filters = _filters.withAtMost(minutes)),
                )
              else ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: KSpace.x3),
                    child: KChipRow(
                      key: const Key('search-filters'),
                      children: [
                        KChip(
                          key: const ValueKey('search-filters-open'),
                          label: filtering
                              ? 'Filters \u00b7 ${_filters.count}'
                              : 'Filters',
                          leading: KIcons.filter,
                          selected: filtering,
                          onTap: () => unawaited(_openFilters()),
                        ),
                        for (final c in _filters.chips)
                          _ActiveFilter(
                            key: ValueKey('search-filter-${c.id}'),
                            label: c.label,
                            onRemove: () =>
                                setState(() => _filters = c.without),
                          ),
                      ],
                    ),
                  ),
                ),
                if (results.isEmpty && loading)
                  const SliverToBoxAdapter(
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (results.isEmpty)
                  SliverToBoxAdapter(
                    child: KEmptyState(
                      key: const Key('search-empty'),
                      icon: KIcons.search,
                      title: 'No messages found',
                      hint: filtering
                          ? 'Try fewer filters or another word.'
                          : 'Try another word, a speaker or a passage.',
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: KSpace.gutter,
                    ),
                    sliver: SliverMainAxisGroup(
                      slivers: [
                        SliverToBoxAdapter(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: Text(
                                  results.length == 1
                                      ? '1 message'
                                      : '${results.length} messages',
                                  key: const Key('search-count'),
                                  style: KharisText.meta.copyWith(
                                    color: context.k.muted,
                                  ),
                                ),
                              ),
                              Flexible(
                                child: KTextLink(
                                  key: const Key('search-sort'),
                                  label: _sortLabel(_sort),
                                  semanticLabel: 'Sort: ${_sortLabel(_sort)}',
                                  onTap: () => unawaited(_openSort()),
                                ),
                              ),
                            ],
                          ),
                        ),
                        KSliverListGroup(
                          key: const Key('search-results'),
                          itemCount: results.length,
                          itemBuilder: (context, i) => MessageRow(
                            key: ValueKey('search-${results[i].id}'),
                            sermon: results[i],
                            onPlay: () => _remember(results[i]),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              SliverPadding(padding: EdgeInsets.only(bottom: bottom)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A filter that is on, as a chip with a cross: a tap takes it off.
class _ActiveFilter extends StatelessWidget {
  const _ActiveFilter({super.key, required this.label, required this.onRemove});

  final String label;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Semantics(
      button: true,
      label: 'Remove $label',
      onTap: onRemove,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(KRadius.chip)),
          side: BorderSide(color: k.line, width: KSize.outline),
        ),
        child: InkWell(
          onTap: onRemove,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.xl),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: KharisText.itemTitle.copyWith(
                    color: k.text,
                    height: 1.0,
                  ),
                ),
                const SizedBox(width: KSpace.sm),
                KIcon(KIcons.close, size: KSize.iconSm, color: k.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Before anything is typed: the last few searches, ways to browse, and
/// "I have…" for how long there is to listen.
class _Start extends ConsumerWidget {
  const _Start({
    required this.onSearch,
    required this.onBrowse,
    required this.onLength,
  });

  final ValueChanged<String> onSearch;

  /// Opens the filters at that facet.
  final ValueChanged<MessageFacet> onBrowse;

  /// Minutes.
  final ValueChanged<int> onLength;

  /// Recent searches shown: a way back, not a history.
  static const int _recentShown = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recent = ref.watch(recentSearchesProvider);
    final forget = ref.read(recentSearchesProvider.notifier);
    final browse = [
      (MessageFacet.theme, 'Themes', KIcons.sparkle),
      if (ref.watch(seriesListProvider.select((s) => s.isNotEmpty)))
        (MessageFacet.series, 'Series', KIcons.collection),
      if (ref.watch(messageBooksProvider.select((b) => b.isNotEmpty)))
        (MessageFacet.book, 'Bible books', KIcons.bookOpen),
      if (ref.watch(archiveYearsProvider.select((y) => y.isNotEmpty)))
        (MessageFacet.date, 'Years', KIcons.calendar),
    ];
    return SliverList.list(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            KSpace.gutter,
            KSpace.md,
            KSpace.gutter,
            0,
          ),
          child: Column(
            key: const Key('search-start'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (recent.isNotEmpty) ...[
                KSectionHeader(
                  title: 'Recent',
                  actionLabel: 'Clear',
                  onAction: forget.clear,
                ),
                KListGroup(
                  children: [
                    for (final q in recent.take(_recentShown))
                      KListRow(
                        key: ValueKey('recent-$q'),
                        title: q,
                        leading: const KIconTile(KIcons.search),
                        trailing: KIconButton(
                          icon: KIcons.close,
                          label: 'Remove $q',
                          onPressed: () => forget.remove(q),
                        ),
                        onTap: () => onSearch(q),
                      ),
                  ],
                ),
                const SizedBox(height: KSpace.section),
              ],
              const KSectionHeader(title: 'Browse'),
              KListGroup(
                children: [
                  for (final (facet, label, icon) in browse)
                    KListRow(
                      key: ValueKey('search-browse-${facet.name}'),
                      title: label,
                      leading: KIconTile(icon),
                      showChevron: true,
                      onTap: () => onBrowse(facet),
                    ),
                ],
              ),
              const SizedBox(height: KSpace.section),
              const KSectionHeader(title: 'I have\u2026'),
            ],
          ),
        ),
        KChipRow(
          children: [
            for (final (minutes, label) in const [
              (15, '15 min'),
              (30, '30 min'),
              (60, 'An hour'),
            ])
              KChip(
                key: ValueKey('search-have-$minutes'),
                label: label,
                onTap: () => onLength(minutes),
              ),
          ],
        ),
      ],
    );
  }
}
