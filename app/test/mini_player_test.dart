import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' as just_audio;

import 'package:kharis_app/features/friends/providers/friends_providers.dart';
import 'package:kharis_app/features/player/presentation/widgets/mini_player.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import 'support/fake_audio_player_service.dart';
import 'support/fake_cache_service.dart';

/// The listener's mini player (M2): time left, Share and Play, closed by a
/// swipe down or the screen-reader action.
void main() {
  const message = Sermon(
    id: 's1',
    title: 'Message 1',
    speaker: 'Pastor A',
    audioUrl: 'https://cdn.example/s1.mp3',
  );

  late FakeAudioPlayerService audio;

  setUp(() => audio = FakeAudioPlayerService());

  Future<void> pumpBar(
    WidgetTester tester, {
    bool friends = false,
    bool simple = false,
  }) async {
    await audio.play(message);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cacheServiceProvider.overrideWithValue(FakeCacheService()),
          audioPlayerServiceProvider.overrideWithValue(audio),
          friendsEnabledProvider.overrideWithValue(friends),
        ],
        child: MaterialApp(
          theme: KharisTheme.light(),
          home: Scaffold(bottomNavigationBar: MiniPlayer(simple: simple)),
        ),
      ),
    );
    audio.playerStates.add(
      just_audio.PlayerState(true, just_audio.ProcessingState.ready),
    );
    audio.durations.add(const Duration(minutes: 54));
    audio.positionValue = const Duration(minutes: 9, seconds: 22);
    audio.positions.add(audio.positionValue);
    await tester.pump();
    await tester.pump();
  }

  testWidgets(
    'shows the time left, Share and Pause, with no −15 or Close button',
    (tester) async {
      await pumpBar(tester);

      expect(find.text('Message 1'), findsOneWidget);
      expect(find.text('45 min left'), findsOneWidget);
      expect(find.byKey(const Key('mini-player-share')), findsOneWidget);
      expect(find.bySemanticsLabel('Back 15 seconds'), findsNothing);
      expect(find.bySemanticsLabel('Pause'), findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w is KIcon && w.asset == KIcons.close),
        findsNothing,
      );
      for (final key in const [
        Key('mini-player-share'),
        Key('mini-player-play'),
      ]) {
        final size = tester.getSize(find.byKey(key));
        expect(
          size.width,
          greaterThanOrEqualTo(KSize.touchMin),
          reason: '$key',
        );
        expect(size.height, greaterThanOrEqualTo(KSize.touchMin));
      }
    },
  );

  testWidgets('Share opens the share sheet in place', (tester) async {
    await pumpBar(tester, friends: true);

    await tester.tap(find.byKey(const Key('mini-player-share')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('player-share-link')), findsOneWidget);
    expect(audio.currentSermon?.id, message.id);
  });

  testWidgets('during setup: Play alone', (tester) async {
    await pumpBar(tester, simple: true);

    expect(find.byKey(const Key('mini-player-play')), findsOneWidget);
    expect(find.byKey(const Key('mini-player-share')), findsNothing);
  });

  testWidgets('screen readers can still close it', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpBar(tester);

    tester.semantics.customAction(
      find.semantics.byLabel(RegExp('Message 1')),
      const CustomSemanticsAction(label: 'Close player'),
    );
    await tester.pump();

    expect(audio.stopCalls, 1);
    expect(find.text('Message 1'), findsNothing);
    semantics.dispose();
  });
}
