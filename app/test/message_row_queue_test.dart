import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/features/messages/presentation/message_list.dart';
import 'package:kharis_app/features/playlists/data/playlist_repository.dart';
import 'package:kharis_app/features/playlists/providers/playlist_providers.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/theme/kharis_theme.dart';

import 'support/fake_audio_player_service.dart';
import 'support/fake_cache_service.dart';

/// A message row's menu, from its ⋯ or a long press.
void main() {
  Sermon sermon(int n, {bool audio = true}) => Sermon(
    id: 's$n',
    title: 'Message $n',
    speaker: 'Pastor A',
    audioUrl: audio ? 'https://cdn.example/s$n.mp3' : '',
    videoId: audio ? null : 'v$n',
  );
  final library = [for (var n = 1; n <= 3; n++) sermon(n)];

  late FakeAudioPlayerService audio;

  setUp(() => audio = FakeAudioPlayerService());

  Future<void> pumpRow(WidgetTester tester, Sermon row) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cacheServiceProvider.overrideWithValue(FakeCacheService()),
          audioPlayerServiceProvider.overrideWithValue(audio),
          playlistRepositoryProvider.overrideWithValue(
            PlaylistRepository(FakeFirebaseFirestore(), uid: 'member-1'),
          ),
          playlistsProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: MaterialApp(
          theme: KharisTheme.light(),
          home: Scaffold(body: MessageRow(sermon: row)),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> longPress(WidgetTester tester, Sermon row) async {
    await tester.longPress(find.text(row.title));
    await tester.pumpAndSettle();
  }

  testWidgets('the row says when and how long, not who', (tester) async {
    await pumpRow(
      tester,
      sermon(9).copyWith(
        publishedAt: DateTime(2021, 5),
        duration: const Duration(minutes: 41),
      ),
    );

    expect(find.text('1 May 2021 · 41 min'), findsOneWidget);
    expect(find.textContaining('Pastor A'), findsNothing);
  });

  testWidgets('the ⋯ opens one flat menu titled with the message', (
    tester,
  ) async {
    await pumpRow(tester, sermon(9));
    await tester.tap(find.byKey(const Key('message-more')));
    await tester.pumpAndSettle();

    expect(find.text('Message 9'), findsNWidgets(2), reason: 'row + title');
    for (final row in [
      'Play next',
      'Add to queue',
      'Add to collection',
      'Download',
      'My notes',
    ]) {
      expect(find.text(row), findsOneWidget);
    }
    expect(audio.calls, isEmpty, reason: 'the row itself was not tapped');
  });

  testWidgets('Add to collection opens the collections', (tester) async {
    await pumpRow(tester, sermon(9));
    await longPress(tester, sermon(9));
    await tester.tap(find.byKey(const Key('sheet-add-to-collection')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('sheet-play-next')), findsNothing);
    expect(find.text('New collection'), findsOneWidget);
  });

  testWidgets('Play next puts it after the message playing and says so', (
    tester,
  ) async {
    await audio.play(library[0], queue: library);
    await pumpRow(tester, sermon(9));
    await longPress(tester, sermon(9));

    await tester.tap(find.byKey(const Key('sheet-play-next')));
    await tester.pumpAndSettle();

    expect(
      [for (final s in audio.queue!.items) s.id],
      ['s1', 's9', 's2', 's3'],
    );
    expect(find.text('Playing next'), findsOneWidget);
    expect(find.byKey(const Key('sheet-play-next')), findsNothing);
  });

  testWidgets('Add to queue puts it before the rest, and Undo takes it back', (
    tester,
  ) async {
    await audio.play(library[0], queue: library);
    await pumpRow(tester, sermon(9));
    await longPress(tester, sermon(9));

    await tester.tap(find.byKey(const Key('sheet-add-to-queue')));
    await tester.pumpAndSettle();

    expect([for (final s in audio.queue!.yours) s.id], ['s9']);
    expect(find.text('Added to your queue'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect([for (final s in audio.queue!.items) s.id], ['s1', 's2', 's3']);
  });

  testWidgets('with nothing playing it is made ready in the player', (
    tester,
  ) async {
    await pumpRow(tester, sermon(9));
    await longPress(tester, sermon(9));

    await tester.tap(find.byKey(const Key('sheet-add-to-queue')));
    await tester.pumpAndSettle();

    expect(audio.queue?.current.id, 's9');
    expect(find.text('Ready to play in the player'), findsOneWidget);
  });

  testWidgets('a video-only message offers no queue actions', (tester) async {
    final videoOnly = sermon(8, audio: false);
    await pumpRow(tester, videoOnly);
    await longPress(tester, videoOnly);

    expect(find.byKey(const Key('sheet-play-next')), findsNothing);
    expect(find.byKey(const Key('sheet-add-to-queue')), findsNothing);
    expect(find.byKey(const Key('sheet-download')), findsNothing);
    expect(find.text('Add to collection'), findsOneWidget);
  });
}
