import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_mobile/features/gamification/domain/reach_tap.dart';
import 'package:gainpath_mobile/features/gamification/presentation/member/reach_tap_view.dart';
import 'reach_tap_recovery_flow_test.dart' show RecoveryHarness;

void main() {
  for (final textScale in [1.0, 2.0]) {
    testWidgets(
        'startup hold preserves board and explains paused countdown at ${textScale}x',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final h = RecoveryHarness();
      addTearDown(h.controller.dispose);
      await h.controller.startCamera(consented: true);
      for (var i = 0; i < 48; i++) {
        h.frame();
      }
      expect(h.controller.engine.phase, ReachTapPhase.countdown);
      await tester.pumpWidget(MaterialApp(
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!),
          home: ReachTapView(
              controller: h.controller,
              viewport: const ColoredBox(color: Colors.black))));
      final board =
          tester.getRect(find.byKey(const ValueKey('reach-tap-board')));
      expect(find.text('3'), findsOneWidget);
      h.frame(missing: true);
      await tester.pump();
      expect(h.controller.engine.startupWaiting, true);
      expect(find.text('Checking tracking · countdown paused'), findsOneWidget);
      expect(find.text('3'), findsNothing);
      expect(
          tester.getRect(find.byKey(const ValueKey('reach-tap-board'))), board);
      expect(tester.takeException(), isNull);
      h.frame();
      await tester.pump();
      expect(h.controller.engine.startupWaiting, false);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('Checking tracking · countdown paused'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
