import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:kharis_app/features/home/data/bible_repository.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/clock_provider.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/ui/components/components.dart';
import 'package:kharis_app/ui/components/k_layout.dart' show kIsLargeText;

import '../message_filters.dart';
import '../message_list.dart';
import 'length_line.dart';

/// What the filters narrow: the search's results, or, with nothing typed,
/// the whole library, newest first.
final filterSourceProvider = Provider<List<Sermon>>((ref) {
  if (ref.watch(sermonSearchProvider).trim().isNotEmpty) {
    return ref.watch(searchResultsProvider);
  }
  return newestFirst(
    ref.watch(sermonsProvider).valueOrNull ?? const <Sermon>[],
  );
});

/// Every filter in one sheet, each choice with how many messages it would
/// show, and "Show 9 messages" at the bottom. [first] leads, opened in full.
/// Completes with the new filters, or null when closed without the button.
Future<MessageFilters?> showMessageFiltersSheet(
  BuildContext context, {
  required MessageFilters filters,
  MessageFacet? first,
}) => showKBottomSheet<MessageFilters>(
  context: context,
  title: 'Filters',
  builder: (_) => MessageFiltersSheet(filters: filters, first: first),
);

/// One choice, before its count.
typedef _Choice = ({String value, String label});

class MessageFiltersSheet extends ConsumerStatefulWidget {
  const MessageFiltersSheet({super.key, required this.filters, this.first});

  final MessageFilters filters;
  final MessageFacet? first;

  @override
  ConsumerState<MessageFiltersSheet> createState() =>
      _MessageFiltersSheetState();
}

class _MessageFiltersSheetState extends ConsumerState<MessageFiltersSheet> {
  /// Choices a long facet shows before "Show all".
  static const int _few = 6;

  final _canon = BibleIndex.bundled();
  late MessageFilters _draft = widget.filters;

  /// Facets showing every choice rather than the busiest [_few].
  late final Set<MessageFacet> _open = {?widget.first};

  void _set(MessageFilters next) => setState(() => _draft = next);

  @override
  Widget build(BuildContext context) {
    final counts = FacetCounts.of(
      ref.watch(filterSourceProvider),
      _draft,
      canon: _canon,
      now: ref.watch(clockProvider)(),
    );
    final sections = [
      for (final f in [
        ?widget.first,
        ...MessageFacet.values.where((f) => f != widget.first),
      ])
        ?_section(f, counts),
    ];
    final show = KButton(
      key: const Key('filters-show'),
      label: switch (counts.total) {
        0 => 'No messages',
        1 => 'Show 1 message',
        final n => 'Show ${NumberFormat.decimalPattern().format(n)} messages',
      },
      rolls: true,
      variant: KButtonVariant.inverse,
      expand: true,
      onPressed: counts.total == 0
          ? null
          : () => Navigator.of(context).pop(_draft),
    );
    final clear = KButton(
      key: const Key('filters-clear'),
      label: 'Clear all',
      variant: KButtonVariant.outline,
      expand: kIsLargeText(context),
      onPressed: _draft.isEmpty ? null : () => _set(const MessageFilters()),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            key: const Key('filters-scroll'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, section) in sections.indexed) ...[
                  if (i > 0) const SizedBox(height: KSpace.section),
                  section,
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: KSpace.x3),
        // At large text the buttons stack, so neither label is cut.
        if (kIsLargeText(context)) ...[
          show,
          const SizedBox(height: KSpace.md),
          clear,
        ] else
          Row(
            children: [
              clear,
              const SizedBox(width: KSpace.lg),
              Expanded(child: show),
            ],
          ),
      ],
    );
  }

  Widget? _section(MessageFacet facet, FacetCounts counts) => switch (facet) {
    MessageFacet.theme => _choices(
      facet,
      [
        for (final t in ref.watch(categoryLabelsProvider))
          if (t != 'All') (value: t, label: t),
      ],
      counts.themes,
      _draft.themes,
      _draft.withThemes,
    ),
    MessageFacet.book => _choices(
      facet,
      [
        for (final b in ref.watch(messageBooksProvider))
          (value: b.usfm, label: b.name),
      ],
      counts.books,
      _draft.books,
      _draft.withBooks,
    ),
    MessageFacet.series => _choices(
      facet,
      [
        for (final s in ref.watch(seriesListProvider))
          (value: s.name, label: s.name),
      ],
      counts.series,
      _draft.series,
      _draft.withSeries,
    ),
    MessageFacet.length => _Section(
      facet: facet,
      state: switch (_draft.atMost) {
        null => 'Any length',
        final most => lengthLimitLabel(most),
      },
      chosen: _draft.atMost != null,
      child: LengthLine(
        counts: counts.lengths,
        atMost: _draft.atMost,
        onChanged: (v) => _set(_draft.withAtMost(v)),
      ),
    ),
    MessageFacet.date => _date(counts),
  };

  /// A facet picked from named choices: the few that would show most, or
  /// all of them in their own order. Those that would show nothing go last,
  /// dim, so nobody walks into an empty page.
  Widget? _choices(
    MessageFacet facet,
    List<_Choice> all,
    Map<String, int> counts,
    Set<String> chosen,
    MessageFilters Function(Set<String>) apply,
  ) {
    if (all.isEmpty) return null;
    int n(_Choice c) => counts[c.value] ?? 0;
    // Never "Show all" for the sake of one more.
    final open = _open.contains(facet) || all.length <= _few + 1;
    final List<_Choice> shown;
    if (open) {
      shown = [...all.where((c) => n(c) > 0), ...all.where((c) => n(c) == 0)];
    } else {
      // Dart's sort isn't stable: ties keep the facet's own order.
      final busiest = all.indexed.toList()
        ..sort((a, b) {
          final byCount = n(b.$2).compareTo(n(a.$2));
          return byCount != 0 ? byCount : a.$1.compareTo(b.$1);
        });
      final top = [for (final (_, c) in busiest.take(_few)) c];
      shown = [
        ...top,
        // A choice that is on is never hidden.
        ...all.where((c) => chosen.contains(c.value) && !top.contains(c)),
      ];
    }
    return _Section(
      facet: facet,
      state: chosen.isEmpty ? 'Any' : '${chosen.length} chosen',
      chosen: chosen.isNotEmpty,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _wrap([
            for (final c in shown)
              CountChip(
                key: ValueKey('filter-${facet.name}-${c.value}'),
                label: c.label,
                count: n(c),
                selected: chosen.contains(c.value),
                onTap: () => _set(
                  apply(
                    chosen.contains(c.value)
                        ? ({...chosen}..remove(c.value))
                        : {...chosen, c.value},
                  ),
                ),
              ),
          ]),
          if (!open) ...[
            const SizedBox(height: KSpace.md),
            KTextLink(
              key: ValueKey('filter-${facet.name}-all'),
              label: 'Show all ${all.length}',
              onTap: () => setState(() => _open.add(facet)),
            ),
          ],
        ],
      ),
    );
  }

  /// "Last 3 months", then every year, then the chosen year's months.
  Widget? _date(FacetCounts counts) {
    final years = ref.watch(archiveYearsProvider);
    if (years.isEmpty) return null;
    final year = _draft.year;
    return _Section(
      facet: MessageFacet.date,
      state: _draft.recent
          ? 'Last 3 months'
          : year == null
          ? 'Any date'
          : yearMonthLabel(year, _draft.month),
      chosen: _draft.recent || year != null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _wrap([
            CountChip(
              key: const ValueKey('filter-date-recent'),
              label: 'Last 3 months',
              count: counts.recent,
              selected: _draft.recent,
              onTap: () => _set(_draft.withDate(recent: !_draft.recent)),
            ),
            for (final y in years)
              CountChip(
                key: ValueKey('filter-date-$y'),
                label: '$y',
                count: counts.years[y] ?? 0,
                selected: y == year,
                onTap: () => _set(_draft.withDate(year: y == year ? null : y)),
              ),
          ]),
          if (year != null) ...[
            const SizedBox(height: KSpace.x3),
            Text(
              'Month in $year',
              style: KharisText.meta.copyWith(color: context.k.muted),
            ),
            const SizedBox(height: KSpace.md),
            _wrap([
              for (var m = 1; m <= 12; m++)
                CountChip(
                  key: ValueKey('filter-month-$m'),
                  label: DateFormat('MMM').format(DateTime(year, m)),
                  count: counts.months[m] ?? 0,
                  selected: _draft.month == m,
                  onTap: () => _set(
                    _draft.withDate(
                      year: year,
                      month: _draft.month == m ? null : m,
                    ),
                  ),
                ),
            ]),
          ],
        ],
      ),
    );
  }

  static Widget _wrap(List<Widget> chips) =>
      Wrap(spacing: KSpace.md, runSpacing: KSpace.md, children: chips);
}

/// A facet: its name, what it is set to, and its choices.
class _Section extends StatelessWidget {
  const _Section({
    required this.facet,
    required this.state,
    required this.chosen,
    required this.child,
  });

  final MessageFacet facet;
  final String state;
  final bool chosen;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Column(
      key: ValueKey('filters-${facet.name}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(
              child: Semantics(
                header: true,
                child: Text(
                  facet.label,
                  style: KharisText.title.copyWith(color: k.text),
                ),
              ),
            ),
            const SizedBox(width: KSpace.md),
            Flexible(
              child: Text(
                state,
                textAlign: TextAlign.end,
                style: KharisText.meta.copyWith(
                  color: chosen ? k.primaryText : k.muted,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: KSpace.xl),
        child,
      ],
    );
  }
}

/// A choice with how many messages it would show. On, it is filled with a
/// tick, so the state doesn't rest on colour; with nothing to show it is dim
/// and can't be turned on.
class CountChip extends StatelessWidget {
  const CountChip({
    super.key,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    // One that is on can always be turned off again.
    final onPressed = count > 0 || selected
        ? () {
            KHaptics.tick();
            onTap();
          }
        : null;
    final fg = selected ? k.onInverse : k.text;
    final n = NumberFormat.decimalPattern().format(count);

    return Semantics(
      button: true,
      enabled: onPressed != null,
      selected: selected,
      label: '$label, ${count == 1 ? '1 message' : '$n messages'}',
      onTap: onPressed,
      excludeSemantics: true,
      child: Opacity(
        opacity: onPressed == null ? KRatio.disabled : 1,
        child: Material(
          // Clear, not absent: the ripple keeps its Material when a filter toggles.
          color: k.inverse.withValues(alpha: selected ? 1 : 0),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.all(Radius.circular(KRadius.chip)),
            side: selected
                ? BorderSide.none
                : BorderSide(color: k.line, width: KSize.outline),
          ),
          child: InkWell(
            onTap: onPressed,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: KSize.chip),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: KSpace.xl,
                  vertical: KSpace.xs,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (selected) ...[
                      KIcon(KIcons.check, size: KSize.iconSm, color: fg),
                      const SizedBox(width: KSpace.xs),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        style: KharisText.itemTitle.copyWith(color: fg),
                      ),
                    ),
                    const SizedBox(width: KSpace.sm),
                    KRollingText(
                      n,
                      style: KharisText.meta.copyWith(
                        color: selected ? k.onInverse : k.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
