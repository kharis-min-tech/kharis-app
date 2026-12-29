import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kharis_app/core/constants/bible_books.dart';
import 'package:kharis_app/features/bible/presentation/bible_listening_provider.dart';
import 'package:kharis_app/features/bible/presentation/screens/reading_screen.dart';
import 'package:kharis_app/features/home/data/bible_repository.dart';
import 'package:kharis_app/features/home/data/kharis_bible_api.dart';
import 'package:kharis_app/shared/providers/bible_provider.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/shared/providers/onboarding_provider.dart';
import 'package:kharis_app/shared/providers/sermon_provider.dart';
import 'package:kharis_app/shared/providers/sound_focus_provider.dart';
import 'package:kharis_app/shared/providers/streaks_provider.dart';
import 'package:kharis_app/ui/components/components.dart';

import 'support/fake_cache_service.dart';
import 'support/fake_just_audio_platform.dart';

const _nkjv = BibleVersion(
  id: 114,
  abbreviation: 'NKJV',
  title: 'New King James Version',
  audio: {Testament.newTestament},
);
const _kjv = BibleVersion(
  id: 1,
  abbreviation: 'KJV',
  title: 'King James Version',
  audio: {Testament.old, Testament.newTestament},
  hasFilms: true,
);
const _niv = BibleVersion(id: 111, abbreviation: 'NIV', title: 'NIV');

class _Repository extends BibleRepository {
  _Repository() : super(appKey: 'test');

  /// `KJV/JHN.3/drama`, in the order asked for.
  final audioRequests = <String>[];
  bool audioFails = false;

  @override
  Future<List<BibleVersion>> getBibles() async => const [_niv, _kjv, _nkjv];

  @override
  Future<List<BibleBook>> getBooks(int bibleId) async =>
      BibleIndex.bundled().books;

  @override
  Future<BiblePassage> getPassage(
    String usfmId, {
    int bibleId = 111,
    String abbreviation = 'NIV',
  }) async => BiblePassage(
    reference: usfmId,
    bibleAbbreviation: abbreviation,
    blocks: [
      PassageBlock(
        styleClass: 'p',
        segments: [
          for (var v = 1; v <= 30; v++)
            PassageSegment(verse: v, text: 'Verse $v of $usfmId.'),
        ],
      ),
    ],
  );

  @override
  Future<BibleAudio> getAudio(
    BibleLocation chapter, {
    required int bibleId,
    required BibleAudioStyle style,
  }) async {
    audioRequests.add('$bibleId/${chapter.passageId}/${style.name}');
    if (audioFails) throw StateError('no audio');
    return BibleAudio(
      url: 'https://cdn.example/${chapter.passageId}.mp3',
      style: style,
      styles: BibleAudioStyle.values,
      verseStarts: [
        for (var v = 1; v <= 30; v++)
          (verse: v, start: Duration(seconds: v * 10)),
      ],
      copyright: 'Audio copyright',
    );
  }

  @override
  Future<List<BibleFilm>> getFilms(
    BibleLocation chapter, {
    required int bibleId,
  }) async => [
    BibleFilm(
      verseStart: 1,
      verseEnd: 21,
      playlist: Uri.parse('https://api.example/playlist.m3u8'),
    ),
  ];
}

void main() {
  late FakeJustAudioPlatform audio;
  late _Repository repo;
  late ProviderContainer container;

  setUp(() => audio = FakeJustAudioPlatform.install());

  Future<void> pump(
    WidgetTester tester,
    BibleVersion version,
    BibleLocation location,
  ) async {
    SharedPreferences.setMockInitialValues({
      SelectedBibleController.idKey: version.id,
      SelectedBibleController.abbreviationKey: version.abbreviation,
      SelectedBibleController.titleKey: version.title,
    });
    final prefs = await SharedPreferences.getInstance();
    repo = _Repository();
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        cacheServiceProvider.overrideWithValue(FakeCacheService()),
        bibleRepositoryProvider.overrideWithValue(repo),
        sermonsProvider.overrideWith((ref) async => const []),
        todayProvider.overrideWithValue(DateTime(2026, 12, 28)),
        dailyContentProvider.overrideWith((ref) => Stream.value(null)),
      ],
    );
    addTearDown(container.dispose);
    // A fresh reader each time, not the last one with new providers.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: KharisTheme.light(),
          home: ReadingScreen(location: location),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // The bar spins while loading, so these pump rather than settle; just_audio
  // loads in real time, which a widget test only passes inside runAsync.
  Future<void> beat(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> listen(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('bible-listen')));
    await beat(tester);
  }

  BibleListening? state() => container.read(bibleListeningProvider);

  /// Takes the reader down so its player and timers are gone.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const SizedBox()),
    );
    await beat(tester);
  }

  testWidgets('Listen is offered only where the version has audio', (
    tester,
  ) async {
    await pump(tester, _niv, const BibleLocation('JHN', 3));
    expect(find.byKey(const Key('bible-listen')), findsNothing);
    expect(find.byKey(const Key('bible-watch')), findsNothing);

    await pump(tester, _nkjv, const BibleLocation('PSA', 23));
    expect(find.byKey(const Key('bible-listen')), findsNothing);

    await pump(tester, _nkjv, const BibleLocation('JHN', 3));
    expect(find.byKey(const Key('bible-listen')), findsOneWidget);
    expect(find.byKey(const Key('bible-watch')), findsNothing);

    await pump(tester, _kjv, const BibleLocation('JHN', 3));
    expect(find.byKey(const Key('bible-watch')), findsOneWidget);
    await pump(tester, _kjv, const BibleLocation('ROM', 8));
    expect(find.byKey(const Key('bible-watch')), findsNothing);
  });

  testWidgets('listening marks the verse being read and brings it into view', (
    tester,
  ) async {
    await pump(tester, _kjv, const BibleLocation('JHN', 3));
    await listen(tester);
    expect(state()!.status, ListeningStatus.playing);
    expect(find.byKey(const Key('bible-listen-bar')), findsOneWidget);

    final scroll = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    expect(scroll.pixels, 0);
    await container.read(bibleListeningProvider.notifier).seekToVerse(25);
    await beat(tester);
    expect(state()!.verse, 25);
    expect(find.textContaining('Verse 25 \u00b7'), findsOneWidget);
    final marked = tester
        .widgetList<KVerse>(find.byType(KVerse))
        .expand((v) => v.parts)
        .where((p) => p.marked);
    expect(marked.map((p) => p.number), [25]);
    expect(scroll.pixels, greaterThan(0));

    // The member scrolls for themselves: the page stays where they put it.
    await tester.dragFrom(const Offset(250, 600), const Offset(0, 300));
    await beat(tester);
    await beat(tester);
    final chosen = scroll.pixels;
    await container.read(bibleListeningProvider.notifier).seekToVerse(28);
    await beat(tester);
    expect(state()!.verse, 28);
    expect(scroll.pixels, chosen);
    await close(tester);
  });

  testWidgets('the end of a chapter carries on into the next', (tester) async {
    await pump(tester, _nkjv, const BibleLocation('JHN', 3));
    await listen(tester);
    audio.player!.complete();
    await beat(tester);
    expect(repo.audioRequests, ['114/JHN.3/drama', '114/JHN.4/drama']);
    expect(state()!.chapter, const BibleLocation('JHN', 4));
    expect(state()!.status, ListeningStatus.playing);
    await close(tester);
  });

  testWidgets('a paused chapter does not start the next one', (tester) async {
    await pump(tester, _kjv, const BibleLocation('JHN', 3));
    await listen(tester);
    await listen(tester);
    expect(state()!.status, ListeningStatus.paused);
    await tester.tap(find.byKey(const Key('bible-toolbar-next')));
    await beat(tester);
    expect(state(), isNull);
    expect(repo.audioRequests, hasLength(1));
    await close(tester);
  });

  testWidgets('changing translation reads on in the new one, or stops', (
    tester,
  ) async {
    await pump(tester, _kjv, const BibleLocation('JHN', 3));
    await listen(tester);
    await container.read(selectedBibleProvider.notifier).select(_nkjv);
    await beat(tester);
    expect(repo.audioRequests.last, '114/JHN.3/drama');
    expect(state()!.status, ListeningStatus.playing);

    await container.read(selectedBibleProvider.notifier).select(_niv);
    await beat(tester);
    expect(state(), isNull);
    expect(audio.player!.playing, isFalse);
    await close(tester);
  });

  testWidgets('it pauses when something else makes sound', (tester) async {
    await pump(tester, _kjv, const BibleLocation('JHN', 3));
    await listen(tester);
    container.read(soundFocusProvider.notifier).claim(kAudioSoundOwner);
    await beat(tester);
    expect(state()!.status, ListeningStatus.paused);
    expect(container.read(soundFocusProvider), kAudioSoundOwner);
    await close(tester);
  });

  testWidgets('a failure says so, and play tries again', (tester) async {
    await pump(tester, _kjv, const BibleLocation('JHN', 3));
    repo.audioFails = true;
    await listen(tester);
    expect(state()!.status, ListeningStatus.failed);
    expect(find.textContaining('play to try again'), findsOneWidget);

    repo.audioFails = false;
    await tester.tap(find.byKey(const Key('bible-listen-toggle')));
    await beat(tester);
    expect(state()!.status, ListeningStatus.playing);

    audio.player!.failStream();
    await beat(tester);
    expect(state()!.status, ListeningStatus.failed);
    await close(tester);
  });

  testWidgets('the voice and speed are kept, and the credit is shown', (
    tester,
  ) async {
    await pump(tester, _kjv, const BibleLocation('JHN', 3));
    await listen(tester);
    await tester.tap(find.byKey(const Key('bible-listen-options')));
    await beat(tester);
    expect(find.text('Audio copyright'), findsOneWidget);
    expect(find.byKey(const Key('bible-brain-terms')), findsOneWidget);

    await tester.tap(find.byKey(const Key('bible-speed-1.25')));
    await beat(tester);
    expect(audio.player!.speed, 1.25);
    await tester.tap(find.byKey(const Key('bible-voice-plain')));
    await beat(tester);
    expect(repo.audioRequests.last, '1/JHN.3/plain');

    final kept = ListeningPreferencesController(
      container.read(sharedPreferencesProvider),
    ).state;
    expect(kept.speed, 1.25);
    expect(kept.style, BibleAudioStyle.plain);
    await close(tester);
  });

  testWidgets('leaving the reader stops the sound', (tester) async {
    await pump(tester, _kjv, const BibleLocation('JHN', 3));
    await listen(tester);
    final player = audio.player!;
    expect(player.playing, isTrue);
    await close(tester);
    expect(player.playing, isFalse);
    expect(container.read(soundFocusProvider), isNull);
  });
}
