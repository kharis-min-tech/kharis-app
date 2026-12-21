// The Moments viewer: full screen, swipe between shorts, a once-only swipe
// hint, tap to pause, and the mini player's message paused on the way in.
// No WebView in tests (see flutter_test_config.dart): the stills stand in.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/features/home/presentation/screens/moments_viewer_screen.dart';
import 'package:kharis_app/shared/providers/audio_provider.dart';
import 'package:kharis_app/shared/providers/cache_provider.dart';
import 'package:kharis_app/shared/providers/moments_provider.dart';
import 'package:kharis_app/theme/kharis_theme.dart';
import 'package:kharis_app/ui/components/k_rising_route.dart';

import 'support/fake_audio_player_service.dart';
import 'support/fake_cache_service.dart';

const _shorts = [
  Moment(videoId: 'a', title: 'Grace is enough', thumbnailUrl: ''),
  Moment(videoId: 'b', title: 'Peace that holds', thumbnailUrl: ''),
  Moment(videoId: 'c', title: 'Joy in the morning', thumbnailUrl: ''),
];

final _hint = find.byKey(const Key('moments-viewer-swipe-hint'));

Future<(FakeAudioPlayerService, FakeCacheService)> _open(
  WidgetTester tester, {
  List<Moment> moments = _shorts,
  int initialIndex = 0,
  FakeCacheService? cache,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final audio = FakeAudioPlayerService();
  final prefs = cache ?? FakeCacheService();
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        audioPlayerServiceProvider.overrideWithValue(audio),
        cacheServiceProvider.overrideWithValue(prefs),
      ],
      child: MaterialApp(
        theme: KharisTheme.light(),
        // Reduced motion: the hint arrow does not bounce forever.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: MomentsViewerScreen(moments: moments, initialIndex: initialIndex),
      ),
    ),
  );
  await tester.pump();
  return (audio, prefs);
}

void main() {
  testWidgets('opens on the tapped short and pauses the mini player', (
    tester,
  ) async {
    final (audio, _) = await _open(tester, initialIndex: 1);
    expect(find.text('Peace that holds'), findsOneWidget);
    expect(audio.pauseCalls, 1);
  });

  testWidgets('swiping up moves to the next short', (tester) async {
    await _open(tester);
    expect(find.text('Grace is enough'), findsOneWidget);

    await tester.fling(
      find.byKey(const Key('moments-viewer-pages')),
      const Offset(0, -500),
      1500,
    );
    await tester.pumpAndSettle();
    expect(find.text('Peace that holds'), findsOneWidget);
    expect(find.text('Grace is enough'), findsNothing);
  });

  testWidgets('the swipe-up hint shows the first time only, and goes on a '
      'swipe', (tester) async {
    final cache = FakeCacheService();
    await _open(tester, cache: cache);
    expect(_hint, findsOneWidget);
    expect(find.text('Swipe up for more'), findsOneWidget);
    expect(cache.preferences[MomentsViewerScreen.swipeHintKey], isTrue);

    await tester.fling(
      find.byKey(const Key('moments-viewer-pages')),
      const Offset(0, -500),
      1500,
    );
    await tester.pumpAndSettle();
    expect(_hint, findsNothing);

    await _open(tester, cache: cache);
    expect(_hint, findsNothing, reason: 'already seen');
  });

  testWidgets('the hint leaves by itself after a few seconds', (tester) async {
    await _open(tester);
    expect(_hint, findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    expect(_hint, findsNothing);
  });

  testWidgets('no hint when there is only one short', (tester) async {
    await _open(tester, moments: [_shorts.first]);
    expect(_hint, findsNothing);
  });

  testWidgets('a tap pauses and a second tap plays', (tester) async {
    await _open(tester);
    final paused = find.byKey(const Key('moments-viewer-paused'));
    expect(paused, findsNothing);

    await tester.tap(find.byKey(const Key('moments-viewer-pages')));
    await tester.pump();
    expect(paused, findsOneWidget);

    await tester.tap(find.byKey(const Key('moments-viewer-pages')));
    await tester.pump();
    expect(paused, findsNothing);
  });

  /// Home with an Open button that raises the viewer as the app does.
  Future<void> raise(WidgetTester tester, {int initialIndex = 0}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioPlayerServiceProvider.overrideWithValue(
            FakeAudioPlayerService(),
          ),
          cacheServiceProvider.overrideWithValue(FakeCacheService()),
        ],
        child: MaterialApp(
          theme: KharisTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                KRisingRoute<void>(
                  builder: (_) => MomentsViewerScreen(
                    moments: _shorts,
                    initialIndex: initialIndex,
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(MomentsViewerScreen), findsOneWidget);
  }

  testWidgets('Close leaves the viewer', (tester) async {
    await raise(tester);
    expect(find.bySemanticsLabel('Close'), findsOneWidget);

    await tester.tap(find.byKey(const Key('moments-viewer-back')));
    await tester.pumpAndSettle();
    expect(find.byType(MomentsViewerScreen), findsNothing);
  });

  testWidgets('a pull down from the first moment closes the viewer', (
    tester,
  ) async {
    await raise(tester);

    await tester.fling(
      find.byKey(const Key('moments-viewer-pages')),
      const Offset(0, 300),
      1500,
    );
    await tester.pumpAndSettle();

    expect(find.byType(MomentsViewerScreen), findsNothing);
  });

  testWidgets('from a later moment, a pull down pages back instead', (
    tester,
  ) async {
    await raise(tester, initialIndex: 1);

    await tester.fling(
      find.byKey(const Key('moments-viewer-pages')),
      const Offset(0, 300),
      1500,
    );
    await tester.pumpAndSettle();

    expect(find.byType(MomentsViewerScreen), findsOneWidget);
    expect(find.text('Grace is enough'), findsOneWidget);
  });
}
