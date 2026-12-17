import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:gainpath_mobile/features/coaching/presentation/coach/coach_time_exception_sheet.dart';
import 'coach_roster_ui_test.dart' show RosterUiFake;

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  for (final scale in [1.0, 2.0]) {
    testWidgets('time off editor fits 320dp at ${scale}x text', (tester) async {
      tester.view.physicalSize = const Size(320, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = RosterUiFake();
      await tester.pumpWidget(MaterialApp(
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!),
          home: Scaffold(
              body: CoachTimeExceptionSheet(
                  repository: repo,
                  roster: repo.snapshot(),
                  isCurrent: () => true))));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Apply blocked time'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Apply blocked time').hitTestable(), findsOneWidget);
      expect(repo.rosterRequests, isEmpty);
    });
  }
}
