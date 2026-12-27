import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/ui/components/k_rising_route.dart';

void main() {
  const pageKey = Key('risen');
  const listKey = Key('risen-list');

  /// A home screen with an Open button that pushes a [KRisingRoute].
  Future<void> pumpHome(
    WidgetTester tester, {
    bool dismissible = true,
    bool scrolling = false,
    double startScrolledTo = 0,
    bool reduceMotion = false,
  }) async {
    Widget page() => Scaffold(
      key: pageKey,
      body: scrolling
          ? ListView(
              key: listKey,
              controller: ScrollController(
                initialScrollOffset: startScrolledTo,
              ),
              children: [
                for (var i = 0; i < 40; i++)
                  SizedBox(height: 60, child: Text('Row $i')),
              ],
            )
          : const Center(child: Text('Risen page')),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  KRisingRoute<void>(
                    dismissible: dismissible,
                    builder: (_) => page(),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byKey(pageKey), findsOneWidget);
  }

  double top(WidgetTester tester) => tester.getTopLeft(find.byKey(pageKey)).dy;

  double height(WidgetTester tester) =>
      tester.view.physicalSize.height / tester.view.devicePixelRatio;

  testWidgets('rises from the bottom, and the screen under it stays put', (
    tester,
  ) async {
    await pumpHome(tester);
    final openButton = tester.getTopLeft(find.text('Open'));

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    expect(top(tester), greaterThan(0));
    expect(top(tester), lessThan(height(tester)));
    expect(tester.getTopLeft(find.text('Open')), openButton);

    await tester.pumpAndSettle();
    expect(top(tester), 0);
  });

  testWidgets('closing (back) slides it back down', (tester) async {
    await pumpHome(tester);
    await open(tester);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(top(tester), greaterThan(0));

    await tester.pumpAndSettle();
    expect(find.byKey(pageKey), findsNothing);
  });

  testWidgets('the page follows a drag down, and closes when let go past a '
      'quarter of the way', (tester) async {
    await pumpHome(tester);
    await open(tester);

    final drag = await tester.startGesture(const Offset(400, 200));
    for (var i = 0; i < 10; i++) {
      await drag.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(top(tester), closeTo(200 - 18, 12), reason: 'follows the finger');

    await drag.up();
    await tester.pumpAndSettle();
    expect(find.byKey(pageKey), findsNothing);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('a short, slow drag settles back open', (tester) async {
    await pumpHome(tester);
    await open(tester);

    final drag = await tester.startGesture(const Offset(400, 200));
    for (var i = 0; i < 4; i++) {
      await drag.moveBy(const Offset(0, 15));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 200));
    await drag.up();
    await tester.pumpAndSettle();

    expect(find.byKey(pageKey), findsOneWidget);
    expect(top(tester), 0);
  });

  testWidgets('a quick flick down closes it, however short', (tester) async {
    await pumpHome(tester);
    await open(tester);

    await tester.fling(find.byKey(pageKey), const Offset(0, 80), 1500);
    await tester.pumpAndSettle();

    expect(find.byKey(pageKey), findsNothing);
  });

  testWidgets('a sideways swipe never moves it', (tester) async {
    await pumpHome(tester);
    await open(tester);

    await tester.dragFrom(const Offset(200, 200), const Offset(300, 60));
    await tester.pumpAndSettle();

    expect(top(tester), 0);
  });

  testWidgets('on a page scrolled down, dragging down scrolls it back up '
      'instead; from the top, the same drag closes it', (tester) async {
    await pumpHome(tester, scrolling: true);
    await open(tester);
    await tester.drag(find.byKey(listKey), const Offset(0, -600));
    await tester.pumpAndSettle();

    await tester.drag(find.byKey(listKey), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(top(tester), 0, reason: 'scrolled, not closed');
    expect(find.text('Row 0'), findsNothing);

    await tester.drag(find.byKey(listKey), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(find.text('Row 0'), findsOneWidget);
    expect(top(tester), 0);

    await tester.drag(find.byKey(listKey), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.byKey(pageKey), findsNothing);
  });

  testWidgets('a page that opens already scrolled down scrolls back up '
      'rather than closing', (tester) async {
    await pumpHome(tester, scrolling: true, startScrolledTo: 600);
    await open(tester);

    await tester.fling(find.byKey(listKey), const Offset(0, 200), 1500);
    await tester.pumpAndSettle();

    expect(find.byKey(pageKey), findsOneWidget);
    expect(top(tester), 0);
  });

  testWidgets('dragging down and back up again leaves it open and the list '
      'where it was', (tester) async {
    await pumpHome(tester, scrolling: true);
    await open(tester);

    final drag = await tester.startGesture(const Offset(400, 200));
    for (var i = 0; i < 5; i++) {
      await drag.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(top(tester), greaterThan(0));
    for (var i = 0; i < 5; i++) {
      await drag.moveBy(const Offset(0, -16));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Row 0'), findsOneWidget, reason: 'list held still');
    await drag.up();
    await tester.pumpAndSettle();

    expect(top(tester), 0);
    expect(tester.getTopLeft(find.text('Row 0')).dy, 0);
  });

  testWidgets('an editor (not dismissible) rises but ignores the drag', (
    tester,
  ) async {
    await pumpHome(tester, dismissible: false);
    await open(tester);

    await tester.fling(find.byKey(pageKey), const Offset(0, 300), 1500);
    await tester.pumpAndSettle();

    expect(find.byKey(pageKey), findsOneWidget);
    expect(top(tester), 0);
  });

  testWidgets('with reduce motion it appears without sliding', (tester) async {
    await pumpHome(tester, reduceMotion: true);

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(top(tester), 0);
  });
}
