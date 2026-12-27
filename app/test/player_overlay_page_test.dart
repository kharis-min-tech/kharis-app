import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' as just_audio;

import 'package:kharis_app/features/notes/data/note_repository.dart';
import 'package:kharis_app/features/notes/data/note_timeline_key.dart';
import 'package:kharis_app/features/notes/presentation/widgets/notepad_editor.dart';
import 'package:kharis_app/features/player/domain/transcript.dart';
import 'package:kharis_app/features/player/presentation/widgets/mini_player.dart';
import 'package:kharis_app/features/player/presentation/widgets/player_actions.dart';
import 'package:kharis_app/shared/models/sermon.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/shared/providers/notes_provider.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/shared/providers/transcript_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import 'support/fake_audio_player_service.dart';
import 'support/fake_cache_service.dart';
import 'support/fake_note_repository.dart';

/// Notes and Transcript open as pages over the player, with the mini player
/// docked.
void main() {
  const message = Sermon(
    id: 's1',
    title: 'Message 1',
    speaker: 'Pastor A',
    audioUrl: 'https://cdn.example/s1.mp3',
    transcriptUrl: 'https://t/1',
  );

  late FakeAudioPlayerService audio;
  late FakeNoteRepository notes;
  Transcript? transcript;

  setUp(() {
    audio = FakeAudioPlayerService();
    notes = FakeNoteRepository();
    transcript = null;
  });

  Future<void> pumpActions(WidgetTester tester) async {
    await audio.play(message);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cacheServiceProvider.overrideWithValue(FakeCacheService()),
          audioPlayerServiceProvider.overrideWithValue(audio),
          notesProvider.overrideWith((ref) => Stream.value(const <Note>[])),
          notesRepositoryProvider.overrideWithValue(notes),
          sermonsProvider.overrideWith((ref) async => const [message]),
          transcriptProvider.overrideWith((ref, url) async => transcript),
        ],
        child: MaterialApp(
          theme: KharisTheme.light(),
          home: const Scaffold(body: PlayerActions(sermon: message)),
        ),
      ),
    );
    audio.playerStates.add(
      just_audio.PlayerState(true, just_audio.ProcessingState.ready),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('Notes is a page over the player: its name over the '
      'message\'s, the notepad, and the mini player docked', (tester) async {
    await pumpActions(tester);

    await tester.tap(find.byKey(const Key('player-action-notes')));
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Back to the player'), findsOneWidget);
    expect(find.text('Notes'), findsOneWidget);
    expect(find.byType(NotepadEditor), findsOneWidget);
    expect(find.byType(MiniPlayer), findsOneWidget);
    expect(find.byKey(const Key('mini-player-skip-back')), findsOneWidget);
    expect(
      find.text('Done'),
      findsNothing,
      reason: 'the page has its own way back',
    );

    await tester.tap(find.byKey(const Key('player-page-back')));
    await tester.pumpAndSettle();
    expect(find.byType(NotepadEditor), findsNothing);
  });

  testWidgets('Transcript is a page too; tapping the mini player goes back '
      'to the player', (tester) async {
    await pumpActions(tester);

    await tester.tap(find.byKey(const Key('player-action-transcript')));
    await tester.pumpAndSettle();

    expect(find.text('Transcript'), findsOneWidget);
    expect(
      find.text('No transcript is available for this message.'),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(
        of: find.byType(MiniPlayer),
        matching: find.text('Message 1'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MiniPlayer), findsNothing);
    expect(find.byKey(const Key('player-action-transcript')), findsOneWidget);
  });

  testWidgets('a long press on a transcript line notes it at its moment', (
    tester,
  ) async {
    transcript = Transcript(const [
      TranscriptSegment(
        start: Duration(minutes: 9, seconds: 40),
        text: 'So the one who was the Lamb is also the giver of gifts.',
      ),
    ]);
    await pumpActions(tester);
    await tester.tap(find.byKey(const Key('player-action-transcript')));
    await tester.pumpAndSettle();

    await tester.longPress(find.textContaining('giver of gifts'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('transcript-line-copy')), findsOneWidget);
    expect(find.byKey(const Key('transcript-line-share')), findsOneWidget);
    await tester.tap(find.text('Note at 9:40'));
    await tester.pumpAndSettle();

    final noted = notes.upserted.single;
    expect(noted.sermonId, NoteTimelineKey.of(message).canonical);
    expect(
      noted.positionMs,
      const Duration(minutes: 9, seconds: 40).inMilliseconds,
    );
    expect(
      noted.body,
      'So the one who was the Lamb is also the giver of gifts.',
    );
    expect(find.text('Added to your notes at 9:40'), findsOneWidget);
  });
}
