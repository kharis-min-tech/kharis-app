import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/features/player/data/playback_history.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_actions.dart';
import 'package:kharis_app/features/player/presentation/widgets/queue_sheet.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/theme/kharis_theme.dart';

import 'support/fake_audio_player_service.dart';
import 'support/fake_cache_service.dart';

/// The player's queue sheet: earlier today, the message playing, Your queue
/// (tap, drag, swipe, long press, Clear), the rest of the list, and Autoplay.
void main() {
  Sermon sermon(int n) => Sermon(
    id: 's$n',
    title: 'Message $n',
    speaker: 'Pastor A',
    audioUrl: 'https://cdn.example/s$n.mp3',
  );
  final library = [for (var n = 1; n <= 5; n++) sermon(n)];
  final noon = DateTime(2026, 12, 19, 12);

  late FakeAudioPlayerService audio;
  late PlaybackHistory history;
  late DateTime clock;

  setUp(() {
    audio = FakeAudioPlayerService();
    clock = DateTime(2026, 12, 19, 8);
    history = PlaybackHistory(FakeCacheService(), clock: () => clock);
  });

  List<String> queueIds() => [for (final s in audio.queue!.items) s.id];

  Widget host(Widget child) => ProviderScope(
    overrides: [
      cacheServiceProvider.overrideWithValue(FakeCacheService()),
      audioPlayerServiceProvider.overrideWithValue(audio),
      playbackHistoryProvider.overrideWithValue(history),
    ],
    child: MaterialApp(
      theme: KharisTheme.light(),
      home: Scaffold(body: child),
    ),
  );

  /// Message 2 playing out of "Grace", Messages 1 to 5, with [added] put on
  /// the queue by the member.
  Future<void> pumpSheet(
    WidgetTester tester, {
    List<Sermon> added = const [],
    Sermon? pick,
  }) async {
    await audio.play(library[1], queue: library, title: 'Grace');
    for (final sermon in added) {
      await audio.addToQueue(sermon);
    }
    if (pick != null) audio.pick(pick);
    await tester.pumpWidget(host(QueueSheet(now: () => noon)));
    await tester.pump();
  }

  testWidgets('the message playing, Your queue, the rest of the series, then '
      'the one Autoplay picked', (tester) async {
    await pumpSheet(tester, added: [sermon(8), sermon(9)], pick: sermon(20));

    expect(
      tester.widget<Text>(find.byKey(const Key('queue-now-playing'))).data,
      'Message 2',
    );
    final inOrder = [
      'Your queue · 2',
      'Message 8',
      'Message 9',
      'Next in Grace · 3',
      'Message 3',
      'Message 4',
      'Message 5',
      'Then Autoplay',
      'Message 20',
      'Autoplay',
    ];
    var above = 0.0;
    for (final text in inOrder) {
      final y = tester.getTopLeft(find.text(text)).dy;
      expect(y, greaterThan(above), reason: text);
      above = y;
    }
    expect(find.text('Message 1'), findsNothing, reason: 'already played');
  });

  testWidgets('a part with nothing in it does not show', (tester) async {
    await pumpSheet(tester);

    expect(find.textContaining('Your queue'), findsNothing);
    expect(find.text('Then Autoplay'), findsNothing);
    expect(find.text('Next in Grace · 3'), findsOneWidget);
  });

  testWidgets('a long list folds to three', (tester) async {
    final long = [for (var n = 1; n <= 30; n++) sermon(n)];
    await audio.play(long.first, queue: long);
    await tester.pumpWidget(host(QueueSheet(now: () => noon)));
    await tester.pump();

    expect(find.text('Next in this list · 29'), findsOneWidget);
    expect(find.text('Message 4'), findsOneWidget);
    expect(find.text('Message 5'), findsNothing);

    await tester.tap(find.byKey(const Key('queue-show-all')));
    await tester.pump();
    expect(find.text('Message 5'), findsOneWidget);
    expect(find.byKey(const Key('queue-show-all')), findsNothing);
  });

  testWidgets('earlier today folds to one line and carries on where a '
      'message stopped', (tester) async {
    history.recordPlay(sermon(7));
    history.markFinished(sermon(7));
    clock = DateTime(2026, 12, 19, 9);
    history.recordPlay(sermon(8));
    history.savePosition(sermon(8), const Duration(minutes: 4, seconds: 5));
    clock = DateTime(2026, 12, 19, 10);
    history.recordPlay(sermon(2)); // the one playing: not history
    await pumpSheet(tester);

    expect(find.text('Earlier today · 2'), findsOneWidget);
    expect(find.text('Message 7'), findsNothing, reason: 'folded');

    await tester.tap(find.byKey(const Key('queue-history')));
    await tester.pump();

    expect(find.text('Finished'), findsOneWidget);
    expect(find.text('Stopped at 4:05, tap to carry on'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Message 7')).dy,
      lessThan(tester.getTopLeft(find.text('Message 8')).dy),
      reason: 'oldest first',
    );

    await tester.tap(find.text('Message 8'));
    await tester.pump();

    expect(audio.current?.id, 's8');
    expect(queueIds(), ['s1', 's2', 's8', 's3', 's4', 's5']);
  });

  testWidgets('tapping an upcoming message plays it', (tester) async {
    await pumpSheet(tester);

    await tester.tap(find.text('Message 4'));
    await tester.pump();

    expect(audio.queueItemSkips, [3]);
    expect(audio.current?.id, 's4');
  });

  testWidgets('swiping a message away takes it off the queue', (tester) async {
    await pumpSheet(tester);

    await tester.drag(find.text('Message 3'), const Offset(-600, 0));
    await tester.pumpAndSettle();

    expect(queueIds(), ['s1', 's2', 's4', 's5']);
    expect(find.text('Message 3'), findsNothing);
    expect(find.text('Next in Grace · 2'), findsOneWidget);
  });

  testWidgets('a long press moves a message to the top of Your queue', (
    tester,
  ) async {
    await pumpSheet(tester, added: [sermon(7), sermon(8), sermon(9)]);

    await tester.longPress(find.text('Message 9'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('queue-move-bottom')),
      findsNothing,
      reason: 'already last of the member\'s own',
    );
    await tester.tap(find.byKey(const Key('queue-move-top')));
    await tester.pumpAndSettle();

    expect(queueIds(), ['s1', 's2', 's9', 's7', 's8', 's3', 's4', 's5']);
  });

  testWidgets('a long press in the rest of the list plays it next', (
    tester,
  ) async {
    await pumpSheet(tester, added: [sermon(9)]);

    await tester.longPress(find.text('Message 5'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('queue-move-top')), findsNothing);
    await tester.tap(find.byKey(const Key('queue-play-next')));
    await tester.pumpAndSettle();

    expect(queueIds(), ['s1', 's2', 's5', 's9', 's3', 's4']);
    expect(find.text('Your queue · 2'), findsOneWidget);
  });

  testWidgets('dragging by the handle reorders Your queue; the rest has no '
      'handles', (tester) async {
    await pumpSheet(tester, added: [sermon(7), sermon(8), sermon(9)]);
    expect(find.byType(ReorderableDragStartListener), findsNWidgets(3));
    final handle = find.descendant(
      of: find.byKey(const ValueKey('queue-s7')),
      matching: find.byType(ReorderableDragStartListener),
    );

    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    // Past the row below (52 tall) but not the one after it.
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(queueIds(), ['s1', 's2', 's8', 's7', 's9', 's3', 's4', 's5']);
  });

  testWidgets('screen readers can move and remove from the row', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpSheet(tester, added: [sermon(7), sermon(8), sermon(9)]);
    List<String> actionsOf(String title) => [
      for (final id
          in tester
                  .getSemantics(find.text(title))
                  .getSemanticsData()
                  .customSemanticsActionIds ??
              [])
        CustomSemanticsAction.getAction(id)!.label!,
    ];

    expect(
      actionsOf('Message 8'),
      unorderedEquals(['Move to top', 'Move to bottom', 'Remove from queue']),
    );
    expect(
      actionsOf('Message 4'),
      unorderedEquals(['Play next', 'Remove from queue']),
    );
    semantics.dispose();
  });

  testWidgets('Clear asks first, then empties only its own part', (
    tester,
  ) async {
    await pumpSheet(tester, added: [sermon(9)]);

    await tester.tap(find.byKey(const Key('queue-clear')));
    await tester.pumpAndSettle();
    expect(find.text('Clear your queue?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(queueIds(), hasLength(6), reason: 'cancelled');

    await tester.tap(find.byKey(const Key('queue-clear')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear').last);
    await tester.pumpAndSettle();
    expect(queueIds(), ['s1', 's2', 's3', 's4', 's5']);

    await tester.tap(find.byKey(const Key('queue-clear-rest')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear').last);
    await tester.pumpAndSettle();
    expect(queueIds(), ['s1', 's2']);
    expect(find.byKey(const Key('queue-empty')), findsOneWidget);
  });

  testWidgets('the Autoplay switch turns it off', (tester) async {
    await pumpSheet(tester);

    await tester.tap(find.byKey(const Key('queue-autoplay')));
    await tester.pump();

    expect(audio.autoplayCalls, [false]);
  });

  testWidgets('the Queue chip opens the sheet while listening, and is not '
      'offered while watching', (tester) async {
    await audio.play(library[1], queue: library);
    await tester.pumpWidget(host(PlayerActions(sermon: library[1])));
    await tester.pump();

    await tester.tap(find.byKey(const Key('player-action-queue')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('queue-now-playing')), findsOneWidget);

    await tester.pumpWidget(
      host(PlayerActions(sermon: library[1], asVideo: true)),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('player-action-queue')), findsNothing);
  });
}
