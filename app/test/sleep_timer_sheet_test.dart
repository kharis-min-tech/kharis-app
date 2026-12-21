import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/features/player/data/sleep_timer.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_controls.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/theme/kharis_theme.dart';

import 'support/fake_audio_player_service.dart';
import 'support/fake_cache_service.dart';

/// The sleep timer's moon in the player and the sheet it opens.
void main() {
  const message = Sermon(
    id: 's1',
    title: 'Message 1',
    speaker: 'Pastor A',
    audioUrl: 'https://cdn.example/s1.mp3',
    duration: Duration(minutes: 44),
  );

  late FakeAudioPlayerService audio;
  late SleepTimer timer;

  setUp(() {
    audio = FakeAudioPlayerService();
    timer = SleepTimer(audio);
  });

  Future<void> pumpControls(WidgetTester tester) async {
    await audio.play(message);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cacheServiceProvider.overrideWithValue(FakeCacheService()),
          audioPlayerServiceProvider.overrideWithValue(audio),
          sleepTimerProvider.overrideWithValue(timer),
        ],
        child: MaterialApp(
          theme: KharisTheme.light(),
          home: const Scaffold(body: Center(child: PlayerControls())),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('player-sleep')));
    await tester.pumpAndSettle();
  }

  testWidgets('the moon opens the choices, End of this message saying how '
      'long that is', (tester) async {
    await pumpControls(tester);
    await openSheet(tester);

    for (final label in [
      'End of this message (in 44 min)',
      '15 minutes',
      '30 minutes',
      '45 minutes',
      '1 hour',
      'Off',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.textContaining('keeps your place'), findsOneWidget);
  });

  testWidgets('a countdown starts, closes the sheet and shows its minutes by '
      'the moon; reopened, it is ticked with its time left', (tester) async {
    await pumpControls(tester);
    await openSheet(tester);

    await tester.tap(find.text('30 minutes'));
    await tester.pumpAndSettle();

    expect(timer.state.value.length, const Duration(minutes: 30));
    expect(find.text('Off'), findsNothing, reason: 'closed');
    expect(find.byKey(const Key('player-sleep-left')), findsOneWidget);
    expect(find.text('30 min'), findsOneWidget);

    await openSheet(tester);
    expect(find.text('30 minutes (stops in 30 min)'), findsOneWidget);
    expect(
      tester.getSemantics(find.text('30 minutes (stops in 30 min)')),
      isSemantics(isChecked: true, hasCheckedState: true),
    );

    await tester.tap(find.text('Off'));
    await tester.pumpAndSettle();
    expect(timer.state.value.isOn, isFalse);
    expect(find.byKey(const Key('player-sleep-left')), findsNothing);
  });

  testWidgets('End of this message holds the engine at the end', (
    tester,
  ) async {
    await pumpControls(tester);
    await openSheet(tester);

    await tester.tap(find.text('End of this message (in 44 min)'));
    await tester.pumpAndSettle();

    expect(timer.state.value.endOfMessage, isTrue);
    expect(audio.stoppingAtEnd, isTrue);
    expect(
      find.bySemanticsLabel('Sleep timer, stopping at the end of this message'),
      findsOneWidget,
    );
    // Cancelling awaits a stream subscription's cancel, which completes on
    // the real event loop, not the test's fake clock.
    await tester.runAsync(timer.cancel);
    expect(audio.stoppingAtEnd, isFalse, reason: 'Off lets the hold go');
  });
}
