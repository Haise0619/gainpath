import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_mobile/features/analytics/domain/coach_statement_print.dart';

void main() {
  test(
      'coach statement preserves report scope, minor units and unavailable ratings',
      () {
    final report = CoachReport(
        firstDate: '2026-12-01',
        throughDate: '2026-12-05',
        policyVersion: 'policy-1',
        sessions: [
          CoachReportSession(
              booking: Booking(
                  id: 'synthetic-session',
                  coachId: 'coach',
                  coachName: 'Coach',
                  memberName:
                      'Synthetic member with a long name for layout review — 陈先生',
                  start: DateTime.utc(2026, 12, 4, 4),
                  branch: 'Synthetic branch',
                  status: BookingStatus.completed,
                  fee: 123.45),
              grossMinor: 12345,
              coachMinor: 9876,
              platformMinor: 2469,
              reversedMinor: 123,
              eligible: true,
              sessionAmountMinor: 12345,
              earningState: CoachEarningState.confirmed)
        ],
        reviewCount: 0,
        averageRating: null,
        coachBasisPoints: 8000,
        grossMinor: 12345,
        coachMinor: 9876,
        platformMinor: 2469,
        reversedMinor: 123);
    final doc = buildCoachStatementPrint(report,
        generatedAt: DateTime.utc(2026, 12, 5, 4));
    expect(doc.scope.map((v) => v.value), contains('2026-12-01 to 2026-12-05'));
    expect(doc.metrics.map((v) => v.value),
        containsAll(['MYR 98.76', 'MYR 123.45', 'MYR 1.23', 'Unavailable']));
    expect(doc.sections.last.paragraphs.join(' '),
        contains('not a payout confirmation'));
    if (const bool.fromEnvironment('PDF_NATIVE_PREVIEW')) {
      File('build/pdf-review/coach.json')
          .writeAsStringSync(jsonEncode(doc.toJson()));
    }
  });
}
