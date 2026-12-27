import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import 'package:kharis_app/core/constants/bible_books.dart';
import 'package:kharis_app/features/home/data/bible_repository.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';

import 'message_list.dart';

/// The kinds of thing Search can be narrowed by.
enum MessageFacet {
  theme('Theme'),
  book('Bible book'),
  length('Length'),
  date('Date'),
  series('Series');

  const MessageFacet(this.label);

  final String label;
}

/// The longest message to show, in minutes, one per stop on the length line;
/// null (the last) is any length.
const List<int?> kLengthStops = [15, 20, 30, 45, 60, null];

/// "Up to 45 min", "Up to an hour".
String lengthLimitLabel(int minutes) =>
    minutes == 60 ? 'Up to an hour' : 'Up to $minutes min';

/// A message's length in whole minutes, as its row shows it; null when
/// unknown.
int? lengthInMinutes(Sermon sermon) {
  final d = sermon.duration;
  if (d == null || d <= Duration.zero) return null;
  return (d.inSeconds / 60).round();
}

/// How far back "Last 3 months" reaches.
DateTime threeMonthsBefore(DateTime now) =>
    DateTime(now.year, now.month - 3, now.day);

/// What the member has narrowed Search to. Choices within one facet widen it
/// (Psalms or Isaiah); choices across facets narrow it (Psalms, under half
/// an hour).
@immutable
class MessageFilters {
  const MessageFilters({
    this.themes = const {},
    this.books = const {},
    this.series = const {},
    this.atMost,
    this.recent = false,
    this.year,
    this.month,
  });

  final Set<String> themes;

  /// USFM codes, such as `PSA`.
  final Set<String> books;
  final Set<String> series;

  /// The longest a message may be, in minutes.
  final int? atMost;

  /// Only the last three months. Never together with [year].
  final bool recent;
  final int? year;

  /// 1 to 12, within [year].
  final int? month;

  bool get isEmpty => count == 0;

  /// How many choices are on, for the Filters button.
  int get count =>
      themes.length +
      books.length +
      series.length +
      (atMost == null ? 0 : 1) +
      (recent || year != null ? 1 : 0);

  MessageFilters withThemes(Set<String> v) => _copy(themes: v);
  MessageFilters withBooks(Set<String> v) => _copy(books: v);
  MessageFilters withSeries(Set<String> v) => _copy(series: v);

  MessageFilters withAtMost(int? minutes) => MessageFilters(
    themes: themes,
    books: books,
    series: series,
    atMost: minutes,
    recent: recent,
    year: year,
    month: month,
  );

  /// Any date, unless told otherwise.
  MessageFilters withDate({bool recent = false, int? year, int? month}) =>
      MessageFilters(
        themes: themes,
        books: books,
        series: series,
        atMost: atMost,
        recent: recent,
        year: year,
        month: month,
      );

  MessageFilters _copy({
    Set<String>? themes,
    Set<String>? books,
    Set<String>? series,
  }) => MessageFilters(
    themes: themes ?? this.themes,
    books: books ?? this.books,
    series: series ?? this.series,
    atMost: atMost,
    recent: recent,
    year: year,
    month: month,
  );

  /// Whether [sermon] passes [facet]'s choices; a facet with none lets
  /// everything through. A message with no known length or date fails only
  /// once that facet is in use.
  bool passes(
    MessageFacet facet,
    Sermon sermon, {
    required BibleIndex canon,
    required DateTime now,
  }) {
    switch (facet) {
      case MessageFacet.theme:
        return themes.isEmpty || themes.contains(sermonTopic(sermon));
      case MessageFacet.book:
        return books.isEmpty || booksOf(sermon, canon).any(books.contains);
      case MessageFacet.series:
        return series.isEmpty || series.contains(sermon.series ?? '');
      case MessageFacet.length:
        final most = atMost;
        if (most == null) return true;
        final minutes = lengthInMinutes(sermon);
        return minutes != null && minutes <= most;
      case MessageFacet.date:
        final at = sermon.publishedAt;
        if (recent) return at != null && !at.isBefore(threeMonthsBefore(now));
        if (year == null) return true;
        return at != null &&
            at.year == year &&
            (month == null || at.month == month);
    }
  }

  bool matches(
    Sermon sermon, {
    required BibleIndex canon,
    required DateTime now,
  }) => MessageFacet.values.every(
    (f) => passes(f, sermon, canon: canon, now: now),
  );

  /// Each choice as a chip: its label, and the filters without it.
  List<({String id, String label, MessageFilters without})> get chips => [
    for (final t in themes)
      (id: 'theme-$t', label: t, without: withThemes({...themes}..remove(t))),
    for (final b in books)
      (
        id: 'book-$b',
        label: bookName(b),
        without: withBooks({...books}..remove(b)),
      ),
    if (atMost case final most?)
      (id: 'length', label: lengthLimitLabel(most), without: withAtMost(null)),
    if (recent)
      (id: 'date', label: 'Last 3 months', without: withDate())
    else if (year case final y?)
      (id: 'date', label: yearMonthLabel(y, month), without: withDate()),
    for (final s in series)
      (id: 'series-$s', label: s, without: withSeries({...series}..remove(s))),
  ];
}

/// "2026", or "March 2026" with a [month].
String yearMonthLabel(int year, int? month) => month == null
    ? '$year'
    : DateFormat('MMMM y').format(DateTime(year, month));

/// "Psalms" for `PSA`.
String bookName(String usfm) {
  for (final b in kCanonBooks) {
    if (b.usfm == usfm) return b.name;
  }
  return usfm;
}

final _booksOf = Expando<Set<String>>('messageBooks');

/// [messageBooks], worked out once per message: the counts ask for it on
/// every change.
Set<String> booksOf(Sermon sermon, BibleIndex canon) =>
    _booksOf[sermon] ??= messageBooks(sermon, canon);

/// How many messages each choice would show, given the search and the other
/// facets. A facet leaves its own choices out of its counts: with Psalms on,
/// Isaiah still says how many it would add.
class FacetCounts {
  FacetCounts._();

  /// Counts over [found], the messages the search matches.
  factory FacetCounts.of(
    Iterable<Sermon> found,
    MessageFilters filters, {
    required BibleIndex canon,
    required DateTime now,
  }) {
    final counts = FacetCounts._();
    void add<K>(Map<K, int> map, K key) => map[key] = (map[key] ?? 0) + 1;
    final since = threeMonthsBefore(now);
    for (final s in found) {
      final failed = [
        for (final f in MessageFacet.values)
          if (!filters.passes(f, s, canon: canon, now: now)) f,
      ];
      if (failed.isEmpty) counts.total++;
      // Counted for a facet when nothing but that facet rules it out.
      if (failed.length > 1) continue;
      bool within(MessageFacet f) => failed.isEmpty || failed.single == f;

      if (within(MessageFacet.theme)) add(counts.themes, sermonTopic(s));
      if (within(MessageFacet.book)) {
        for (final b in booksOf(s, canon)) {
          add(counts.books, b);
        }
      }
      if (within(MessageFacet.series)) {
        final name = s.series ?? '';
        if (name.isNotEmpty) add(counts.series, name);
      }
      if (within(MessageFacet.length)) {
        final minutes = lengthInMinutes(s);
        if (minutes != null) {
          counts.lengths[kLengthStops.indexWhere(
            (stop) => stop == null || minutes <= stop,
          )]++;
        }
      }
      if (within(MessageFacet.date)) {
        final at = s.publishedAt;
        if (at != null) {
          add(counts.years, at.year);
          if (at.year == filters.year) add(counts.months, at.month);
          if (!at.isBefore(since)) counts.recent++;
        }
      }
    }
    return counts;
  }

  /// Messages every filter lets through.
  int total = 0;
  final Map<String, int> themes = {};
  final Map<String, int> books = {};
  final Map<String, int> series = {};

  /// Messages longer than the stop before and no longer than this one, one
  /// per [kLengthStops].
  final List<int> lengths = List.filled(kLengthStops.length, 0);
  final Map<int, int> years = {};

  /// Months of the chosen year.
  final Map<int, int> months = {};

  /// Messages from the last three months.
  int recent = 0;
}
