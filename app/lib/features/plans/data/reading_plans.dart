import 'package:flutter/foundation.dart';

import 'package:kharis_app/core/constants/bible_books.dart';
import 'package:kharis_app/features/home/data/bible_repository.dart';

/// A plan is read at your own pace; a challenge is a bigger stretch the
/// church takes on together.
enum PlanKind { plan, challenge }

/// A Bible reading plan: whole chapters spread over a number of days.
@immutable
class ReadingPlan {
  const ReadingPlan._({
    required this.id,
    required this.title,
    required this.kind,
    required this.summary,
    required this.days,
  });

  /// [chapters] spread over [dayCount] days as evenly as they go, in order.
  factory ReadingPlan.spread({
    required String id,
    required String title,
    required PlanKind kind,
    required String summary,
    required List<BibleLocation> chapters,
    required int dayCount,
  }) {
    final n = chapters.length;
    return ReadingPlan._(
      id: id,
      title: title,
      kind: kind,
      summary: summary,
      days: [
        for (var d = 0; d < dayCount; d++)
          chapters.sublist(d * n ~/ dayCount, (d + 1) * n ~/ dayCount),
      ],
    );
  }

  final String id;
  final String title;
  final PlanKind kind;

  /// One line on what the plan covers.
  final String summary;

  /// The chapters of each day, day 1 first.
  final List<List<BibleLocation>> days;

  int get length => days.length;

  /// What day [index] (from 0) reads, as people say it: "John 8",
  /// "Luke 9–11", "Matthew 28 · Mark 1–2".
  String dayLabel(int index) => readingLabel(days[index]);
}

/// [chapters] named run by run: "Luke 9–11", "Matthew 28 · Mark 1–2".
String readingLabel(List<BibleLocation> chapters) {
  final runs = <String>[];
  var i = 0;
  while (i < chapters.length) {
    final first = chapters[i];
    var last = first;
    while (i + 1 < chapters.length &&
        chapters[i + 1].usfm == first.usfm &&
        chapters[i + 1].chapter == last.chapter + 1) {
      last = chapters[++i];
    }
    final name = _bookName(first.usfm);
    runs.add(
      last.chapter == first.chapter
          ? '$name ${first.chapter}'
          : '$name ${first.chapter}–${last.chapter}',
    );
    i++;
  }
  return runs.join(' · ');
}

String _bookName(String usfm) =>
    kCanonBooks.firstWhere((b) => b.usfm == usfm).name;

/// Every chapter of the books named by [usfm], in order.
List<BibleLocation> chaptersOf(List<String> usfm) => [
  for (final code in usfm)
    for (
      var c = 1;
      c <= kCanonBooks.firstWhere((b) => b.usfm == code).chapters;
      c++
    )
      BibleLocation(code, c),
];

/// Every chapter of the New Testament, Matthew 1 to Revelation 22.
List<BibleLocation> _newTestament() => chaptersOf([
  for (final b in kCanonBooks)
    if (b.testament == Testament.newTestament) b.usfm,
]);

/// The plans and challenges the app offers, challenges first.
final List<ReadingPlan> kReadingPlans = [
  ReadingPlan.spread(
    id: 'nt-90',
    title: 'New Testament in 3 months',
    kind: PlanKind.challenge,
    summary: 'All 260 chapters, about three a day.',
    chapters: _newTestament(),
    dayCount: 90,
  ),
  ReadingPlan.spread(
    id: 'gospels-30',
    title: 'The Gospels in 30 days',
    kind: PlanKind.challenge,
    summary: 'Matthew, Mark, Luke and John, about three chapters a day.',
    chapters: chaptersOf(['MAT', 'MRK', 'LUK', 'JHN']),
    dayCount: 30,
  ),
  ReadingPlan.spread(
    id: 'john-21',
    title: 'Gospel of John in 21 days',
    kind: PlanKind.plan,
    summary: 'One chapter a day through the Gospel of John.',
    chapters: chaptersOf(['JHN']),
    dayCount: 21,
  ),
  ReadingPlan.spread(
    id: 'esther-10',
    title: 'Esther in 10 days',
    kind: PlanKind.plan,
    summary: 'One chapter a day through the book of Esther.',
    chapters: chaptersOf(['EST']),
    dayCount: 10,
  ),
  ReadingPlan.spread(
    id: 'romans-16',
    title: 'Romans in 16 days',
    kind: PlanKind.plan,
    summary: 'One chapter a day through Paul’s letter to the Romans.',
    chapters: chaptersOf(['ROM']),
    dayCount: 16,
  ),
  ReadingPlan.spread(
    id: 'proverbs-31',
    title: 'Proverbs in 31 days',
    kind: PlanKind.plan,
    summary: 'A chapter of wisdom for every day of the month.',
    chapters: chaptersOf(['PRO']),
    dayCount: 31,
  ),
  ReadingPlan.spread(
    id: 'psalms-30',
    title: 'Psalms in 30 days',
    kind: PlanKind.plan,
    summary: 'All 150 psalms, five a day.',
    chapters: chaptersOf(['PSA']),
    dayCount: 30,
  ),
];

/// The plan with [id], or null.
ReadingPlan? readingPlanById(String id) =>
    kReadingPlans.where((p) => p.id == id).firstOrNull;
