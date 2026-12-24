import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kharis_app/features/home/data/bible_repository.dart';
import 'package:kharis_app/features/messages/presentation/message_filters.dart';
import 'package:kharis_app/features/messages/presentation/screens/message_search_screen.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';

Sermon _s(
  String id, {
  String theme = 'Faith & Growth',
  int? minutes,
  DateTime? at,
  String? passage,
  String? series,
  String? title,
}) => Sermon(
  id: id,
  title: title ?? 'Message $id',
  speaker: 'David Antwi',
  audioUrl: 'https://cdn.example/$id.mp3',
  category: theme,
  duration: minutes == null ? null : Duration(minutes: minutes),
  publishedAt: at,
  passages: [?passage],
  series: series,
);

void main() {
  final canon = BibleIndex.bundled();
  final now = DateTime(2026, 12, 24);
  final library = [
    _s('1', minutes: 12, at: DateTime(2026, 12, 1), passage: 'Psalms 23'),
    _s('2', minutes: 44, at: DateTime(2026, 3, 1), passage: 'Isaiah 40'),
    _s(
      '3',
      theme: 'Parenting & Children',
      minutes: 38,
      at: DateTime(2025, 3, 1),
      passage: 'Psalms 127',
      series: 'Home',
    ),
    _s('4', theme: 'Parenting & Children', at: DateTime(2025, 6, 1)),
  ];

  FacetCounts counts(MessageFilters f) =>
      FacetCounts.of(library, f, canon: canon, now: now);
  List<String> ids(MessageFilters f) => [
    for (final s in library)
      if (f.matches(s, canon: canon, now: now)) s.id,
  ];

  group('FacetCounts', () {
    test('another facet narrows a count; its own does not', () {
      expect(counts(const MessageFilters()).books, {'PSA': 2, 'ISA': 1});

      final parenting = counts(
        const MessageFilters(themes: {'Parenting & Children'}),
      );
      expect(parenting.total, 2);
      expect(parenting.books, {'PSA': 1}, reason: 'Isaiah would add none');
      expect(parenting.themes, {
        'Faith & Growth': 2,
        'Parenting & Children': 2,
      }, reason: 'still says what the other theme would add');
    });

    test('every count is what choosing it gives', () {
      const filters = MessageFilters(themes: {'Faith & Growth'});
      final c = counts(filters);
      for (final b in ['PSA', 'ISA']) {
        expect(c.books[b], ids(filters.withBooks({b})).length, reason: b);
      }
      for (final y in [2025, 2026]) {
        expect(c.years[y] ?? 0, ids(filters.withDate(year: y)).length);
      }
      expect(c.recent, ids(filters.withDate(recent: true)).length);
      for (final (i, stop) in kLengthStops.indexed) {
        if (stop == null) continue;
        expect(
          c.lengths.take(i + 1).fold(0, (a, b) => a + b),
          ids(filters.withAtMost(stop)).length,
          reason: 'up to $stop',
        );
      }
    });

    test('months belong to the chosen year', () {
      expect(counts(const MessageFilters()).months, isEmpty);
      expect(counts(const MessageFilters(year: 2025)).months, {3: 1, 6: 1});
    });
  });

  test('an unknown length drops out only when length matters', () {
    expect(ids(const MessageFilters()), ['1', '2', '3', '4']);
    expect(ids(const MessageFilters(atMost: 60)), ['1', '2', '3']);
    expect(ids(const MessageFilters(atMost: 15)), ['1']);
  });

  test('chips name each choice and take only it away', () {
    const f = MessageFilters(
      themes: {'Faith & Growth'},
      books: {'PSA'},
      atMost: 60,
      year: 2026,
      month: 3,
    );
    expect(f.count, 4);
    expect(
      [for (final c in f.chips) c.label],
      ['Faith & Growth', 'Psalms', 'Up to an hour', 'March 2026'],
    );
    final left = f.chips[1].without;
    expect(left.books, isEmpty);
    expect(left.count, 3);
  });

  group('Recent searches', () {
    test('a half-typed word is finished from the message it found', () {
      final s = _s('9', title: 'What Happens When We Pray?', series: 'Prayer');
      expect(completedQuery('what happe', s), 'what happens');
      expect(completedQuery('pray', s), 'pray', reason: 'a whole word');
      expect(completedQuery('jericho', s), 'jericho', reason: 'elsewhere');
    });

    test('the finished search replaces the half-typed one, and only that', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final recent = c.read(recentSearchesProvider.notifier);
      for (final q in ['prayer', 'what happe', 'what happens']) {
        recent.add(q);
      }
      expect(c.read(recentSearchesProvider), ['what happens', 'prayer']);
      recent.add('prayer and fasting');
      expect(c.read(recentSearchesProvider), [
        'prayer and fasting',
        'what happens',
        'prayer',
      ]);
    });
  });
}
