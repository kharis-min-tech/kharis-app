import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/features/friends/providers/friends_providers.dart';
import 'package:kharis_app/features/notes/data/note_repository.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_actions.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_controls.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/shared/providers/notes_provider.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import 'support/design_harness.dart';
import 'support/fake_audio_player_service.dart';
import 'support/fake_cache_service.dart';

/// The player's labelled actions row and its ⋯ menu.
void main() {
  const message = Sermon(
    id: 's1',
    title: 'Message 1',
    speaker: 'Pastor A',
    audioUrl: 'https://cdn.example/s1.mp3',
    transcriptUrl: 'https://t/1',
  );
  final at = DateTime(2026, 12, 19);

  late FakeAudioPlayerService audio;
  late List<Note> notes;

  setUp(() {
    audio = FakeAudioPlayerService();
    notes = const [];
  });

  Widget host(Widget child, {double scale = 1, bool? friends}) => ProviderScope(
    overrides: [
      if (friends != null) friendsEnabledProvider.overrideWithValue(friends),
      cacheServiceProvider.overrideWithValue(FakeCacheService()),
      audioPlayerServiceProvider.overrideWithValue(audio),
      notesProvider.overrideWith((ref) => Stream.value(notes)),
      sermonsProvider.overrideWith((ref) async => const [message]),
    ],
    child: MaterialApp(
      theme: KharisTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.gutter),
          child: child,
        ),
      ),
    ),
  );

  testWidgets(
    'listening: Notes, Transcript, Queue, Sleep and Share, each labelled, '
    'in one row',
    (tester) async {
      await audio.play(message);
      await tester.pumpWidget(host(const PlayerActions(sermon: message)));
      await tester.pump();

      final keys = const [
        Key('player-action-notes'),
        Key('player-action-transcript'),
        Key('player-action-queue'),
        Key('player-action-sleep'),
        Key('player-action-share'),
      ];
      for (final label in ['Notes', 'Transcript', 'Queue', 'Sleep', 'Share']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      final xs = [for (final k in keys) tester.getCenter(find.byKey(k)).dx];
      expect(xs, [...xs]..sort());
      expect(find.byKey(const Key('player-action-count')), findsNothing);
    },
  );

  testWidgets('with Friends on, Share is one sheet: people, then a link, '
      'and adds no extra action', (tester) async {
    await tester.pumpWidget(
      host(const PlayerActions(sermon: message), friends: true),
    );
    await tester.pump();

    expect(find.text('Send to friends'), findsNothing);
    await tester.tap(find.byKey(const Key('player-action-share')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('player-share-friends')), findsOneWidget);
    expect(find.byKey(const Key('player-share-link')), findsOneWidget);
    expect(find.byKey(const Key('player-share-copy')), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const Key('player-share-friends'))).dy,
      lessThan(
        tester.getTopLeft(find.byKey(const Key('player-share-link'))).dy,
      ),
    );

    // A friend opens the send sheet with them already ticked.
    final person = find.byWidgetPredicate(
      (w) => w.key.toString().contains('player-share-friend-'),
    );
    expect(person, findsWidgets);
    await tester.tap(person.first);
    await tester.pumpAndSettle();
    expect(find.text('Send to 1'), findsOneWidget);
  });

  testWidgets('with Friends off, Share goes straight to the link', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(const PlayerActions(sermon: message), friends: false),
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('player-action-share')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('player-share-friends')), findsNothing);
    expect(find.byKey(const Key('player-share-link')), findsNothing);
  });

  testWidgets('watching: no Queue or Sleep, which are the audio engine\'s', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(const PlayerActions(sermon: message, asVideo: true)),
    );
    await tester.pump();

    expect(find.byKey(const Key('player-action-queue')), findsNothing);
    expect(find.byKey(const Key('player-action-sleep')), findsNothing);
    expect(find.byKey(const Key('player-action-share')), findsOneWidget);
  });

  testWidgets('Notes counts the moments marked in the message\'s notes', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    notes = [
      Note(
        id: 'n1',
        sermonId: 's1',
        sermonTitle: 'Message 1',
        body: '[1:05] Grace is received\n[15:00] Mercy triumphs',
        createdAt: at,
        updatedAt: at,
      ),
    ];
    await tester.pumpWidget(host(const PlayerActions(sermon: message)));
    await tester.pump();
    await tester.pump();

    expect(
      find.descendant(
        of: find.byKey(const Key('player-action-count')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Notes, 2'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('on a 320-wide phone at 200% text the row scrolls rather than '
      'overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      host(const PlayerActions(sermon: message), scale: 2),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('player-action-notes')), findsOneWidget);
  });

  testWidgets('all five actions fit a 360-wide phone without scrolling', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Real letter widths; the test font's are far wider.
    await tester.runAsync(loadDesignAssets);
    await tester.pumpWidget(host(const PlayerActions(sermon: message)));
    await tester.pump();

    final share = tester.getRect(find.byKey(const Key('player-action-share')));
    expect(share.right, lessThanOrEqualTo(360));
  });

  testWidgets('the ⋯ menu offers Add to collection, and leaves Repeat to the '
      'controls', (tester) async {
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showPlayerMoreSheet(context, message),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('player-more-collection')), findsOneWidget);
    expect(find.text('Repeat this message'), findsNothing);
  });

  testWidgets('the listening controls carry Repeat, which loops the message', (
    tester,
  ) async {
    await audio.play(message);
    await tester.pumpWidget(host(const PlayerControls()));
    await tester.pump();

    await tester.tap(find.byKey(const Key('player-repeat')));
    await tester.pumpAndSettle();
    expect(audio.repeatOne, isTrue);
    expect(find.byKey(const Key('player-sleep')), findsNothing);
  });
}
