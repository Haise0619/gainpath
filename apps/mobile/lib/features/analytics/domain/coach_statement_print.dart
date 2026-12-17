import 'package:gainpath_domain/analytics.dart';
import 'package:gainpath_domain/coaching.dart';

ReportPrintDocument buildCoachStatementPrint(CoachReport report,
    {required DateTime generatedAt}) {
  String money(int minor) => 'MYR ${(minor / 100).toStringAsFixed(2)}';
  String date(DateTime value) => value.toIso8601String().substring(0, 10);
  final completed = report.sessions
      .where((s) => (s.rawStatus ?? s.booking.status.name) == 'completed')
      .toList();
  return ReportPrintDocument(
      title: 'Coach earnings statement',
      subject: 'Sandbox coaching activity',
      generatedAt: generatedAt
          .toUtc()
          .add(const Duration(hours: 8))
          .toIso8601String()
          .substring(0, 19)
          .replaceFirst('T', ' '),
      timeZone: 'Asia/Kuala_Lumpur (UTC+08:00)',
      scope: [
        ReportPrintFact(
            'Date range', '${report.firstDate} to ${report.throughDate}'),
        const ReportPrintFact(
            'Scope', 'Current coach; loaded performance report'),
        const ReportPrintFact('Currency', 'MYR'),
        ReportPrintFact('Earnings policy', report.policyVersion),
      ],
      metrics: [
        ReportPrintFact('Coach earnings', money(report.coachMinor)),
        ReportPrintFact('Eligible session revenue', money(report.grossMinor)),
        ReportPrintFact('Platform share', money(report.platformMinor)),
        ReportPrintFact('Reversed earnings', money(report.reversedMinor)),
        ReportPrintFact('Completed sessions', '${completed.length}'),
        ReportPrintFact(
            'Average rating',
            report.averageRating == null
                ? 'Unavailable'
                : '${report.averageRating!.toStringAsFixed(1)} / 5'),
      ],
      sections: [
        ReportPrintSection(title: 'Completed session details', paragraphs: [
          'Only eligible sessions contribute to coach earnings. Amounts use the saved earnings policy.',
          if (completed.isEmpty)
            'No completed sessions were included in this report.',
        ], columns: [
          'Session / member',
          'Session amount',
          'Coach earnings',
          'Earnings status'
        ], weights: [
          2,
          1,
          1,
          1.2
        ], rows: [
          for (final s in completed)
            [
              '${date(coachMalaysiaTime(s.booking.start.millisecondsSinceEpoch))}\n${s.booking.memberName.trim().isEmpty ? 'Member' : s.booking.memberName}\n${s.serviceName}',
              s.sessionAmountMinor == null
                  ? 'Unavailable'
                  : money(s.sessionAmountMinor!),
              s.eligible ? money(s.coachMinor) : 'Not eligible',
              s.earningState.label,
            ]
        ]),
        ReportPrintSection(title: 'Session references', columns: [
          'Date',
          'Booking reference',
          'Reversed earnings'
        ], weights: [
          1,
          2,
          1
        ], rows: [
          for (final s in report.sessions)
            [
              date(coachMalaysiaTime(s.booking.start.millisecondsSinceEpoch)),
              s.booking.id,
              money(s.reversedMinor)
            ]
        ]),
        ReportPrintSection(title: 'Notes and limitations', paragraphs: [
          'This is a sandbox earnings statement, not a payout confirmation or tax invoice.',
          'Member reviews in this report: ${report.reviewCount}. A missing average rating is unavailable, never zero.',
          'Reversed earnings are displayed separately. They are not subtracted a second time from the saved coach earnings total.',
          'The export freezes the loaded report date range. A chart grouping or selected chart bucket does not change this statement period.',
        ]),
      ]);
}
