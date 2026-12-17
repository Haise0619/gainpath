import 'package:gainpath_domain/analytics.dart';
import 'admin_reporting_gateway.dart';
import 'business_dashboard_metrics.dart';
import 'report_print_document.dart';

/// Overview is an executive summary, not the full CSV projection.
/// Only existing validated aggregates are used; no record-level data is copied.
ReportPrintDocument buildOverviewPrintDocument(AdminReportingSnapshot snapshot,
    {required DateTime generatedAt}) {
  final base = buildAdminPrintDocument(
      title: 'Overview analytics',
      query: snapshot.query,
      capturedAt: snapshot.capturedAt,
      generatedAt: generatedAt,
      rows: const []);
  final available = snapshot.isAvailable && snapshot.operations != null;
  final ops = available ? snapshot.operations : null;
  final business = available && snapshot.unified != null
      ? BusinessDashboardMetrics(snapshot, null)
      : null;
  final revenue = available
      ? business?.revenueMinor ?? snapshot.totalRevenue?.minorUnits
      : null;
  final membership = business?.membershipMinor ?? ops?.membershipMinor;
  final coaching = business?.coachingMinor ?? ops?.coachingMinor;
  final bookings =
      available ? business?.bookings ?? snapshot.totalBookingsCount : null;
  String count(int? n) => n?.toString() ?? 'Unavailable';
  String money(int? n) =>
      n == null ? 'Unavailable' : 'MYR ${(n / 100).toStringAsFixed(2)}';
  final months = <String, int>{};
  if (business != null) {
    for (final m in business.monthly) {
      months[m.month] = m.minor;
    }
  } else if (ops != null) {
    for (final d in ops.daily) {
      final key = d.date.substring(0, 7);
      months[key] = (months[key] ?? 0) + d.receiptsMinor;
    }
  }
  final yearly = months.length > 12;
  final trend = <String, int>{};
  for (final e in months.entries) {
    final key = yearly ? e.key.substring(0, 4) : e.key;
    trend[key] = (trend[key] ?? 0) + e.value;
  }
  final entries = trend.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  final statuses = <String, int>{...?ops?.statuses};
  if (business != null) {
    for (final e in business.summary.appointments.entries) {
      if (e.key != 'total') statuses[e.key] = (statuses[e.key] ?? 0) + e.value;
    }
  }
  String statusLabel(String key) => key
      .replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .replaceAll('_', ' ');
  final sections = <ReportPrintSection>[
    ReportPrintSection(title: 'At a glance', paragraphs: [
      if (!available)
        'Overview data is unavailable. No totals or trends have been estimated.'
      else
        'Booking activity totals ${count(bookings)} in the selected period. Recorded value totals ${money(revenue)}: membership ${money(membership)} and coaching ${money(coaching)}.',
      if (available)
        'Active members and coaches are the current account census, not historical counts for the selected dates.',
    ]),
    if (entries.isNotEmpty && entries.any((e) => e.value != 0))
      ReportPrintSection(
          title: yearly ? 'Yearly recorded value' : 'Monthly recorded value',
          paragraphs: [
            yearly
                ? 'All selected months are aggregated by year; values are MYR.'
                : 'Recorded value by calendar month (MYT), in MYR. Partial boundary months include only selected dates.'
          ],
          columns: [
            yearly ? 'Year' : 'Month',
            'MYR'
          ],
          rows: [
            for (final e in entries) [e.key, (e.value / 100).toStringAsFixed(2)]
          ],
          barColumns: [
            1
          ])
    else
      ReportPrintSection(title: 'Recorded-value trend', paragraphs: [
        available
            ? 'No recorded-value activity in the selected period.'
            : 'Trend unavailable.'
      ]),
    if (membership == 0 && coaching == 0)
      ReportPrintSection(title: 'Recorded-value composition', paragraphs: [
        'Membership MYR 0.00 · Coaching MYR 0.00. No recorded value to compare.'
      ])
    else if (membership != null && coaching != null)
      ReportPrintSection(title: 'Recorded-value composition', columns: [
        'Stream',
        'MYR'
      ], rows: [
        ['Membership', (membership / 100).toStringAsFixed(2)],
        ['Coaching', (coaching / 100).toStringAsFixed(2)]
      ], barColumns: [
        1
      ]),
    if (statuses.isNotEmpty && statuses.values.every((v) => v == 0))
      ReportPrintSection(
          title: 'Booking status',
          paragraphs: ['No bookings in the selected period.'])
    else if (statuses.isNotEmpty)
      ReportPrintSection(title: 'Booking status', paragraphs: [
        business != null
            ? 'Current status of booking activity: existing bookings by creation date; FYP appointments by scheduled start. This is not capacity utilization.'
            : 'Current status of bookings created in the selected period; this is not capacity utilization.'
      ], columns: [
        'Status',
        'Bookings'
      ], rows: [
        for (final e in statuses.entries)
          [statusLabel(e.key), e.value.toString()]
      ], barColumns: [
        1
      ]),
    ReportPrintSection(title: 'Basis & coverage', paragraphs: [
      'Recorded value is not settled funds, net income or payouts. ${business != null ? 'Includes existing test-payment receipts and persistent FYP simulated administrative value.' : 'Amounts use eligible confirmed test-payment receipts only.'}',
      'Snapshot captured ${base.scope.firstWhere((f) => f.label == 'Captured').value} MYT. Bounded source reads are not an atomic cross-collection snapshot.',
      if (ops != null && ops.unsupported.isNotEmpty)
        'Unavailable measures: ${ops.unsupported.map(statusLabel).join(', ')}.',
      'This PDF contains summaries and aggregates. Use Export CSV for the full available data projection. No individual member, booking or payment records are included.',
    ]),
  ];
  return ReportPrintDocument(
      title: base.title,
      subject: 'Business performance summary',
      generatedAt: base.generatedAt,
      timeZone: base.timeZone,
      scope: base.scope
          .where((f) => f.label == 'Date range' || f.label == 'Branch'),
      metrics: [
        ReportPrintFact('Active members',
            count(available ? snapshot.activeMembersCount : null)),
        ReportPrintFact('Active coaches',
            count(available ? snapshot.activeCoachesCount : null)),
        ReportPrintFact('Booking activity', count(bookings)),
        ReportPrintFact('Recorded value', money(revenue))
      ],
      sections: sections);
}
