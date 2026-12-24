import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/features/player/presentation/widgets/seek_bar.dart';
import 'package:kharis_app/ui/components/components.dart';

import 'support/design_harness.dart';

void main() {
  setUpAll(loadDesignAssets);

  Widget host(Widget child, {bool still = false}) => MaterialApp(
    theme: KharisTheme.light(),
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: still),
      child: Scaffold(body: Center(child: child)),
    ),
  );

  double scaleOf(WidgetTester tester) => tester
      .widget<ScaleTransition>(
        find.descendant(
          of: find.byType(KPop<bool>),
          matching: find.byType(ScaleTransition),
        ),
      )
      .scale
      .value;

  Widget heart(bool on) => KPop<bool>(
    value: on,
    when: (_, on) => on,
    child: const SizedBox.square(dimension: 20),
  );

  testWidgets('a pop marks the change asked for, not the first build or the '
      'way back', (tester) async {
    await tester.pumpWidget(host(heart(true)));
    expect(scaleOf(tester), 1);
    await tester.pumpWidget(host(heart(false)));
    await tester.pump(const Duration(milliseconds: 80));
    expect(scaleOf(tester), 1);
    await tester.pumpWidget(host(heart(true)));
    await tester.pump(const Duration(milliseconds: 40));
    expect(scaleOf(tester), isNot(1));
    await tester.pumpAndSettle();
    expect(scaleOf(tester), 1);
  });

  testWidgets('with reduce motion nothing moves, and the state still shows', (
    tester,
  ) async {
    await tester.pumpWidget(host(heart(false), still: true));
    await tester.pumpWidget(host(heart(true), still: true));
    await tester.pump(const Duration(milliseconds: 40));
    expect(scaleOf(tester), 1);

    Widget icon(bool playing) =>
        KPlayPauseIcon(playing: playing, size: 24, color: Colors.black);
    await tester.pumpWidget(host(icon(false), still: true));
    await tester.pumpWidget(host(icon(true), still: true));
    expect(tester.widget<KIcon>(find.byType(KIcon)).asset, KIcons.pause);
  });

  testWidgets('play turns into pause and settles as the icon', (tester) async {
    Widget icon(bool playing) =>
        KPlayPauseIcon(playing: playing, size: 24, color: Colors.black);
    await tester.pumpWidget(host(icon(false)));
    expect(tester.widget<KIcon>(find.byType(KIcon)).asset, KIcons.play);
    await tester.pumpWidget(host(icon(true)));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byType(KIcon), findsNothing, reason: 'mid-change');
    await tester.pumpAndSettle();
    expect(tester.widget<KIcon>(find.byType(KIcon)).asset, KIcons.pause);
  });

  testWidgets('dragging across a note ticks once', (tester) async {
    final felt = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          felt.add('${call.arguments}');
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      host(
        SizedBox(
          width: 300,
          child: SeekBar(
            position: Duration.zero,
            duration: const Duration(minutes: 30),
            pins: const [Duration(minutes: 15)],
            onSeek: (_) {},
          ),
        ),
      ),
    );
    final box = tester.getRect(find.byType(SeekBar));
    final drag = await tester.startGesture(box.topLeft + const Offset(60, 20));
    for (var i = 0; i < 8; i++) {
      await drag.moveBy(const Offset(20, 0));
      await tester.pump();
    }
    await drag.up();
    expect(felt, ['HapticFeedbackType.selectionClick']);
  });

  test('every tab has a filled icon', () {
    for (final icon in [
      KIcons.home,
      KIcons.messages,
      KIcons.bible,
      KIcons.gift,
      KIcons.more,
    ]) {
      expect(KIcons.chosen(icon), isNot(icon));
    }
  });
}
