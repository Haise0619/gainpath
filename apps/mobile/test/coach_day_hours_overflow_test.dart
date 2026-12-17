import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_mobile/features/coaching/presentation/coach/coach_specific_date_sheet.dart';
import 'support/coach_availability_fake.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  for (final scale in [1.0, 2.0]) {
    testWidgets('day time editor fits 320dp at ${scale}x text', (tester) async {
      tester.view.physicalSize = const Size(320, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = AvailabilityFake()
        ..stored = [
          DatedCoachWindow(
              branchId: 'main',
              startAtMillis: 1792116000000,
              endAtMillis: 1792117800000)
        ];
      await tester.pumpWidget(MaterialApp(
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!),
          home: Scaffold(
              body: CoachSpecificDateSheet(
                  repository: repo,
                  coachId: 'coach',
                  isCurrent: () => true,
                  initialDate: '2026-10-16'))));
      await tester.pumpAndSettle();
      final edit = find.byTooltip('Edit window').first;
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Update Window'));
      await tester.pumpAndSettle();
      expect(find.text('10:00'), findsWidgets);
      expect(find.text('Times in Malaysia (GMT+8)'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(find.text('Update Window').hitTestable(), findsOneWidget);
    });
  }
}
