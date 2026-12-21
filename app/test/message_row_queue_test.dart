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

/// Play next and Add to queue from a message row's long press.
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
          home: Scaffold(
            body: MessageRow(sermon: row, queue: [row]),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> longPress(WidgetTester tester, Sermon row) async {
    await tester.longPress(find.text(row.title));
    await tester.pumpAndSettle();
  }

  testWidgets('the long press leads with Play next and Add to queue, titled '
      'with the message', (tester) async {
    await pumpRow(tester, sermon(9));
    await longPress(tester, sermon(9));

    expect(find.byKey(const Key('sheet-play-next')), findsOneWidget);
    expect(find.byKey(const Key('sheet-add-to-queue')), findsOneWidget);
    expect(find.text('Message 9'), findsNWidgets(2), reason: 'row + title');
    expect(find.text('Add to collection'), findsOneWidget, reason: 'label');
  });

  testWidgets('Play next puts it after the message playing and says so', (
    tester,
  ) async {
    await audio.play(library[0], queue: library);
    await pumpRow(tester, sermon(9));
    await longPress(tester, sermon(9));

    await tester.tap(find.byKey(const Key('sheet-play-next')));
    await tester.pumpAndSettle();

    expect([for (final s in audio.queue!.items) s.id], [
      's1',
      's9',
      's2',
      's3',
    ]);
    expect(find.text('Playing next'), findsOneWidget);
    expect(find.byKey(const Key('sheet-play-next')), findsNothing);
  });

  testWidgets('Add to queue puts it last and says so', (tester) async {
    await audio.play(library[0], queue: library);
    await pumpRow(tester, sermon(9));
    await longPress(tester, sermon(9));

    await tester.tap(find.byKey(const Key('sheet-add-to-queue')));
    await tester.pumpAndSettle();

    expect(audio.queue!.items.last.id, 's9');
    expect(find.text('Added to the queue'), findsOneWidget);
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
    expect(find.text('Add to collection'), findsOneWidget, reason: 'title');
  });
}
