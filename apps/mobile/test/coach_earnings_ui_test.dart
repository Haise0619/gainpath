import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_domain/analytics.dart';
import 'package:gainpath_mobile/features/analytics/presentation/coach/earnings_screen.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('Coach dashboard scopes retention and earnings to the report',
      (tester) async {
    tester.view.physicalSize = const Size(375, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    ReportPrintDocument? exported;
    CoachReportSession session(
        String id, DateTime start, BookingStatus status, int earnings) {
      return CoachReportSession(
        booking: Booking(
          id: id,
          coachId: 'coach-1',
          coachName: 'Coach Jack',
          memberName: 'Alice Tan',
          start: start,
          branch: 'branch-1',
          status: status,
          fee: earnings / 100,
        ),
        grossMinor: earnings,
        coachMinor: earnings,
        platformMinor: 0,
        reversedMinor: 0,
        eligible: earnings > 0,
      );
    }

    await tester.pumpWidget(MaterialApp(
      home: EarningsScreen(
        connected: true,
        exportReportPdf: (report) async { exported = report; return true; },
        report: CoachReport(
          firstDate: '2026-10-29',
          throughDate: '2026-11-03',
          policyVersion: 'test',
          sessions: [
            session('completed', DateTime.utc(2026, 10, 31, 16),
                BookingStatus.completed, 4000),
            session('confirmed', DateTime.utc(2026, 11, 2),
                BookingStatus.confirmed, 0),
            session('cancelled', DateTime.utc(2026, 11, 3),
                BookingStatus.cancelled, 0),
          ],
          reviewCount: 0,
          averageRating: null,
          coachBasisPoints: 8000,
          grossMinor: 4000,
          coachMinor: 4000,
          platformMinor: 0,
          reversedMinor: 0,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Booking Retention Rate'), findsOneWidget);
    expect(find.text('67%'), findsOneWidget);
    expect(find.text('2 of 3 bookings retained'), findsOneWidget);
    expect(find.text('RM 40.00'), findsWidgets);
    expect(find.text('No reviews yet'), findsOneWidget);
    expect(find.text('Avg / Session'), findsOneWidget);
    expect(find.text('Best Week'), findsOneWidget);
    final avgTile = find.ancestor(
      of: find.text('Avg / Session'),
      matching: find.byType(Container),
    ).first;
    final bestWeekTile = find.ancestor(
      of: find.text('Best Week'),
      matching: find.byType(Container),
    ).first;
    expect(
      tester.getSize(avgTile).height,
      equals(tester.getSize(bestWeekTile).height),
    );
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byIcon(Icons.ios_share_rounded));
    await tester.tap(find.byIcon(Icons.ios_share_rounded));
    await tester.pumpAndSettle();
    expect(exported!.scope.first.value, '2026-10-29 to 2026-11-03');
    expect(exported!.metrics.first.value, 'MYR 40.00');
  });

  testWidgets(
      'Coach Earnings screen calculates commission and allows statement export',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    List<String>? exportedLines;
    final completedSession = Booking(
      id: 'bk-comp-1',
      coachId: 'coach-1',
      coachName: 'Coach Jack',
      memberName: 'Alice Tan',
      start: DateTime.now().subtract(const Duration(days: 2)),
      durationMin: 60,
      branch: 'branch-1',
      status: BookingStatus.completed,
      fee: 50.0,
    );
    final sessions = List.generate(
        25,
        (i) => CoachReportSession(
              booking: Booking(
                  id: 'bk-comp-${i + 1}',
                  coachId: completedSession.coachId,
                  coachName: completedSession.coachName,
                  memberName: completedSession.memberName,
                  start: completedSession.start,
                  branch: completedSession.branch,
                  status: BookingStatus.completed,
                  fee: 50),
              grossMinor: 6250,
              coachMinor: 5000,
              platformMinor: 1250,
              reversedMinor: 0,
              eligible: true,
              earningState: CoachEarningState.confirmed,
            ));

    await tester.pumpWidget(
      MaterialApp(
        home: EarningsScreen(
          connected: true,
          exportPdf: (lines) async {
            exportedLines = lines;
            return true;
          },
          report: CoachReport(
            firstDate: coachMalaysiaDate(DateTime.now()
                .subtract(const Duration(days: 30))
                .millisecondsSinceEpoch),
            throughDate:
                coachMalaysiaDate(DateTime.now().millisecondsSinceEpoch),
            policyVersion: 'test',
            sessions: sessions,
            reviewCount: 8,
            averageRating: 4.9,
            coachBasisPoints: 8000,
            grossMinor: 6250 * 25,
            coachMinor: 5000 * 25,
            platformMinor: 1250 * 25,
            reversedMinor: 0,
          ),
          rating: 4.9,
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('TOTAL EARNED'), findsOneWidget);
    expect(find.text('RM 1250.00'), findsWidgets);
    expect(find.text('4.9 / 5'), findsOneWidget);
    expect(find.text('8 reviews'), findsOneWidget);

    final exportIcon = find.byIcon(Icons.ios_share_rounded);
    expect(exportIcon, findsOneWidget);

    await tester.tap(exportIcon);
    await tester.pumpAndSettle();

    await tester.pumpAndSettle();

    expect(find.text('Statement PDF saved.'), findsOneWidget);
    expect(exportedLines, isNotNull);
    expect(
        exportedLines!.where((line) => line.contains('bk-comp-')).length, 25);
    expect(exportedLines!.any((line) => line.contains('bk-comp-1')), isTrue);
    expect(exportedLines!.any((line) => line.contains('Verified for Payout')),
        isFalse);
  });
}
