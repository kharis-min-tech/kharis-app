import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kharis_app/features/home/data/daily_content_repository.dart';
import 'package:kharis_app/features/home/data/daily_rotation.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/shared/providers/clock_provider.dart';

void main() {
  final day = DateTime(2026, 12, 30);
  Sermon item(String id) => Sermon(
    id: id,
    title: 'Sermon $id',
    speaker: 'Speaker',
    audioUrl: 'https://example.org/$id.mp3',
  );
  final pool = [
    item('latest'),
    item('bad').copyWith(audioUrl: ''),
    item('clip').copyWith(duration: const Duration(seconds: 15)),
    for (int i = 0; i < 120; i++) item('$i'),
  ];
  test('Studio outranks calendar and calendar outranks rotation', () {
    const manual = DailyMessage(sermonId: 'latest', note: 'Manual');
    final calendar = {'2026-12-30': '17'};
    expect(
      selectDailyMessage(
        day: day,
        manual: manual,
        newestFirst: pool,
        calendar: calendar,
      ),
      same(manual),
    );
    expect(
      selectDailyMessage(
        day: day,
        manual: null,
        newestFirst: pool,
        calendar: calendar,
      )?.sermonId,
      '17',
    );
    expect(
      selectDailyMessage(
        day: day,
        manual: null,
        newestFirst: pool.take(3).toList(),
      ),
      isNull,
    );
  });
  test(
    'stable across order, excludes newest and unusable, rotates across new year',
    () {
      final picks = <String>{};
      for (int n = 0; n < 120; n++) {
        final d = DateTime(2026, 12, 30 + n);
        final pick = selectDailyMessage(
          day: d,
          manual: null,
          newestFirst: pool,
        )!.sermonId;
        expect(
          pick,
          selectDailyMessage(
            day: d,
            manual: null,
            newestFirst: [pool.first, ...pool.skip(1).toList().reversed],
          )!.sermonId,
        );
        expect(int.tryParse(pick), isNotNull);
        expect(picks.add(pick), isTrue);
      }
    },
  );
  testWidgets('midnight replaces Studio selection with next date fallback', (
    t,
  ) async {
    var now = DateTime(2026, 12, 30, 23, 59, 59);
    final container = ProviderContainer(
      overrides: [
        clockProvider.overrideWithValue(() => now),
        studioDailyProvider.overrideWith(
          (ref) async => ref.watch(dailyDayProvider).day == 30
              ? const DailyMessage(sermonId: 'manual')
              : null,
        ),
        homeLatestSermonsProvider.overrideWithValue(pool),
      ],
    );
    final sub = container.listen(
      dailyMessageProvider,
      (_, __) {},
      fireImmediately: true,
    );
    await t.pump(const Duration(milliseconds: 10));
    await t.pump(const Duration(milliseconds: 10));
    expect(sub.read().requireValue?.sermonId, 'manual');
    now = DateTime(2026, 12, 31);
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(milliseconds: 10));
    expect(
      sub.read().requireValue?.sermonId,
      selectDailyMessage(day: now, manual: null, newestFirst: pool)!.sermonId,
    );
    sub.close();
    container.dispose();
    await t.pump(const Duration(milliseconds: 10));
  });
}
