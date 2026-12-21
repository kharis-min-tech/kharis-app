import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/ui/components/components.dart';

/// Switching tabs was a hard cut; the new tab now slides in along the nav.
void main() {
  Widget app(int index, {bool reduceMotion = false}) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: KTabMotion(index: index, child: const _Counter()),
    ),
  );

  double dx(WidgetTester tester) => tester
      .widget<Transform>(
        find
            .descendant(
              of: find.byType(KTabMotion),
              matching: find.byType(Transform),
            )
            .first,
      )
      .transform
      .getTranslation()
      .x;

  double opacity(WidgetTester tester) => tester
      .widget<FadeTransition>(
        find.descendant(
          of: find.byType(KTabMotion),
          matching: find.byType(FadeTransition),
        ),
      )
      .opacity
      .value;

  testWidgets('a tab to the right slides in from the right as it fades in', (
    tester,
  ) async {
    await tester.pumpWidget(app(0));
    expect(dx(tester), 0);
    expect(opacity(tester), 1);

    await tester.pumpWidget(app(2));
    await tester.pump(const Duration(milliseconds: 40));
    expect(dx(tester), greaterThan(0));
    expect(opacity(tester), lessThan(1));

    await tester.pumpAndSettle();
    expect(dx(tester), 0);
    expect(opacity(tester), 1);
  });

  testWidgets('a tab to the left slides in from the left', (tester) async {
    await tester.pumpWidget(app(3));
    await tester.pumpWidget(app(1));
    await tester.pump(const Duration(milliseconds: 40));
    expect(dx(tester), lessThan(0));
  });

  testWidgets('the tabs keep their state through the motion', (tester) async {
    await tester.pumpWidget(app(0));
    await tester.tap(find.text('0'));
    await tester.pump();
    expect(find.text('1'), findsOneWidget);

    await tester.pumpWidget(app(1));
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget, reason: 'not rebuilt from scratch');
  });

  testWidgets('nothing moves with reduce motion on', (tester) async {
    await tester.pumpWidget(app(0, reduceMotion: true));
    await tester.pumpWidget(app(2, reduceMotion: true));
    await tester.pump(const Duration(milliseconds: 40));
    expect(dx(tester), 0);
    expect(opacity(tester), 1);
  });
}

class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int _taps = 0;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => setState(() => _taps++),
    child: Text('$_taps'),
  );
}
