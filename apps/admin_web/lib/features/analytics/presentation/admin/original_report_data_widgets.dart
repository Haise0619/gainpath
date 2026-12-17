import 'admin_report_presentation.dart';
import '../../application/business_dashboard_metrics.dart';
import 'package:flutter/material.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import '../../application/admin_reporting_gateway.dart';
import '../../application/admin_operational_metrics.dart';

String reportMoney(int? minor) =>
    minor == null ? 'MYR —' : 'MYR ${(minor / 100).toStringAsFixed(2)}';
String reportCalendarDate(DateTime value) =>
    value.toUtc().add(adminReportZone).toIso8601String().substring(0, 10);

class OriginalBookingBars extends StatelessWidget {
  const OriginalBookingBars({super.key, required this.days});
  final List<AdminOperationalDay> days;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final minimumWidth =
            days.length * MediaQuery.textScalerOf(context).scale(44);
        final width = minimumWidth > c.maxWidth ? minimumWidth : c.maxWidth;
        return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
                width: width,
                child: Column(children: [
                  BarChart.data([
                    for (final d in days)
                      ChartDatum(
                          categoryLabel: d.date,
                          seriesLabel: 'Bookings created',
                          unit: 'bookings',
                          value: d.bookingsCreated)
                  ], height: 150),
                  if (days.isNotEmpty)
                    Row(children: [
                      for (final day in days)
                        Expanded(
                            child: Text(day.date.substring(5),
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                style: const TextStyle(
                                    fontSize: 9.5, color: AppColors.inkSoft)))
                    ]),
                ])));
      });
}

/// Data binding inside the existing chart panels, using their original chart.
class OriginalReceiptTrend extends StatelessWidget {
  const OriginalReceiptTrend(
      {super.key, required this.snapshot, this.membershipOnly = false});
  final AdminReportingSnapshot snapshot;
  final bool membershipOnly;
  @override
  Widget build(BuildContext context) {
    final days = snapshot.operations!.daily;
    final values = days
        .map((d) => membershipOnly ? d.membershipMinor : d.receiptsMinor)
        .toList();
    if (days.isEmpty) {
      return const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Center(
              child: Text('No confirmed receipts in this reporting period.')));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (values.length == 1)
        SizedBox(
            height: 130,
            child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.circle, size: 9, color: AppColors.primary),
              const SizedBox(height: 8),
              Text('${days.single.date} · ${reportMoney(values.single)}')
            ])))
      else
        TrendChart.data([
          for (var i = 0; i < days.length; i++)
            ChartDatum(
                categoryLabel: days[i].date,
                seriesLabel: membershipOnly
                    ? 'Membership collections'
                    : 'Recorded collections',
                value: values[i] / 100,
                unit: 'MYR',
                decimalPlaces: 2)
        ]),
      const SizedBox(height: 8),
      Text('${days.first.date} – ${days.last.date} · Malaysia dates',
          style: Theme.of(context).textTheme.bodySmall),
      const Text(
          'Recorded collections by date. Review and refund cases are excluded.'),
    ]);
  }
}

class OriginalReceiptBreakdown extends StatelessWidget {
  const OriginalReceiptBreakdown({super.key, required this.snapshot});
  final AdminReportingSnapshot snapshot;
  @override
  Widget build(BuildContext context) {
    final ops = snapshot.operations!, total = snapshot.totalRevenue!.minorUnits;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ProgressRow('Membership', total == 0 ? 0 : ops.membershipMinor / total,
          reportMoney(ops.membershipMinor)),
      const SizedBox(height: 6),
      ProgressRow('Coaching', total == 0 ? 0 : ops.coachingMinor / total,
          reportMoney(ops.coachingMinor),
          color: AppColors.accent),
      const SizedBox(height: 14),
      const Divider(height: 1, color: AppColors.hairline),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.warning.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.warning.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: [
            const Icon(Icons.rate_review_outlined,
                size: 16, color: AppColors.warning),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Review-associated clearances: ${reportMoney(ops.reviewMinor)} · ${ops.reviewCount} records',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.ink,
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.hairline),
        ),
        child: Row(
          children: [
            const Icon(Icons.remove_circle_outline_rounded,
                size: 16, color: AppColors.inkSoft),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Refunded-associated clearances: ${reportMoney(ops.refundedMinor)} · ${ops.refundedCount} records',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.ink,
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded,
              size: 14, color: AppColors.inkSoft),
          SizedBox(width: 6),
          Expanded(
            child: Text(
              'Collection values use original recorded clearance dates; they do not establish settled cash, net income, refund transfers or payouts.',
              style: TextStyle(
                fontSize: 11.5,
                color: AppColors.inkSoft,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    ]);
  }
}

class OriginalReportContext extends StatelessWidget {
  const OriginalReportContext({super.key, required this.snapshot});
  final AdminReportingSnapshot snapshot;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 8),
      child: AdminReportDetails(
          title: 'Reporting period & coverage',
          child: Text(
              '${reportCalendarDate(snapshot.query.range.start)} – ${reportCalendarDate(snapshot.query.range.end.subtract(const Duration(milliseconds: 1)))} · Malaysia (UTC+08:00) · '
              'Current account census; bookings by creation time; receipts by clearance time. '
              '${snapshot.unified == null ? '' : BusinessDashboardMetrics.revenueDefinition} '
              'Read ${snapshot.operations!.sourceReadStartedAt.toUtc().add(adminReportZone).toIso8601String().substring(11, 19)}–'
              '${snapshot.capturedAt.toUtc().add(adminReportZone).toIso8601String().substring(11, 19)} UTC+08:00.',
              style: Theme.of(context).textTheme.bodySmall)));
}
