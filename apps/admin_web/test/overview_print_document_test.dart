import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/gainpath_domain.dart' show Money;
import 'package:gainpath_admin_web/features/analytics/application/admin_reporting_gateway.dart';
import 'package:gainpath_admin_web/features/analytics/application/admin_operational_metrics.dart';
import 'package:gainpath_admin_web/features/analytics/application/overview_print_document.dart';
import 'package:gainpath_admin_web/features/analytics/presentation/admin/report_print_html.dart';
import 'business_dashboard_test.dart' show businessSnapshot;
import 'firebase_admin_reporting_test.dart' as support;

void main() {
  final query = AdminReportQuery(
      range: DateTimeRange(
          start: DateTime.utc(2026, 11, 30, 16),
          end: DateTime.utc(2027, 1, 1, 16)));
  AdminReportingSnapshot fixture(
      {bool empty = false, bool longRange = false, int? monthCount}) {
    final days = empty
        ? <AdminOperationalDay>[]
        : [
            for (var i = 0; i < (monthCount ?? (longRange ? 24 : 2)); i++)
              AdminOperationalDay(
                  date: DateTime.utc(2026, longRange ? i + 1 : i + 12)
                      .toIso8601String()
                      .substring(0, 10),
                  bookingsCreated: 2,
                  scheduledStarts: 1,
                  receiptsMinor: 10000,
                  membershipMinor: 6000,
                  coachingMinor: 4000),
          ];
    return AdminReportingSnapshot(
        query: longRange
            ? AdminReportQuery(
                range: DateTimeRange(
                    start: DateTime.utc(2025, 12, 31, 16),
                    end: DateTime.utc(2027, 12, 31, 16)))
            : query,
        capturedAt: DateTime.utc(2026, 12, 10),
        totalRevenue: Money(minorUnits: days.length * 10000, currency: 'MYR'),
        activeMembersCount: empty ? 0 : 22,
        activeCoachesCount: 9,
        totalBookingsCount: empty ? 0 : 4,
        operations: AdminOperationalMetrics(
            scheduledStarts: 2,
            statuses: {'completed': empty ? 0 : 3, 'cancelled': empty ? 0 : 1},
            membershipMinor: days.length * 6000,
            coachingMinor: days.length * 4000,
            confirmedCount: days.length,
            reviewMinor: 0,
            reviewCount: 0,
            refundedMinor: 0,
            refundedCount: 0,
            sourceReadStartedAt: DateTime.utc(2026, 12, 10),
            sourceCounts: {},
            daily: days,
            unsupported: ['Capacity utilization']));
  }

  test(
      'Overview is a summary with true MYT scope, money units and vector graphs',
      () {
    final doc = buildOverviewPrintDocument(fixture(),
        generatedAt: DateTime.utc(2026, 12, 10));
    expect(doc.metrics.length, 4);
    expect(doc.metrics.last.value, 'MYR 200.00');
    expect(doc.scope.first.value, '2026-12-01 to 2027-01-01');
    expect(doc.sections.first.title, 'At a glance');
    final html = reportPrintHtml(doc);
    expect(html, contains('<svg'));
    expect(html, contains('Monthly recorded value'));
    expect(html, contains('MYR 100.00'));
    expect(html, isNot(contains('Whole report. Section')));
    expect(html, contains('not settled'));
  });
  test('Unavailable never becomes zero or an invented graph', () {
    final doc = buildOverviewPrintDocument(
        AdminReportingSnapshot.unavailable(query: query),
        generatedAt: DateTime.utc(2026));
    expect(doc.metrics.every((f) => f.value == 'Unavailable'), isTrue);
    expect(reportPrintHtml(doc), isNot(contains('<svg')));
  });
  test('Empty values remain zero with no misleading timeline', () {
    final doc = buildOverviewPrintDocument(fixture(empty: true),
        generatedAt: DateTime.utc(2026));
    expect(doc.metrics.last.value, 'MYR 0.00');
    expect(
        doc.sections.any((s) => s.title == 'Monthly recorded value'), isFalse);
    expect(reportPrintHtml(doc), contains('No recorded-value activity'));
  });
  test('Long ranges aggregate every month without silently dropping values',
      () {
    final doc = buildOverviewPrintDocument(fixture(longRange: true),
        generatedAt: DateTime.utc(2026));
    final trend =
        doc.sections.firstWhere((s) => s.title == 'Yearly recorded value');
    expect(trend.rows.length, 2);
    expect(trend.rows.map((r) => double.parse(r[1])).reduce((a, b) => a + b),
        2400);
  });
  test('SVG text is escaped and does not expose source cells as markup', () {
    final s = fixture();
    final doc = buildOverviewPrintDocument(
        AdminReportingSnapshot(
            query: AdminReportQuery(range: query.range, branchId: '<script>'),
            capturedAt: s.capturedAt,
            operations: s.operations,
            totalRevenue: s.totalRevenue),
        generatedAt: DateTime.utc(2026));
    expect(reportPrintHtml(doc), contains('&lt;script&gt;'));
    expect(reportPrintHtml(doc), isNot(contains('<script>')));
  });
  test('Unified totals and provenance match the existing business dashboard',
      () {
    final doc = buildOverviewPrintDocument(
        businessSnapshot(support.reportingQuery),
        generatedAt: DateTime.utc(2026, 12, 10));
    expect(doc.metrics.last.value, 'MYR 239.00');
    expect(doc.metrics[2].value, '26');
    final trend =
        doc.sections.firstWhere((s) => s.title == 'Monthly recorded value');
    expect(
        trend.rows.map((r) => double.parse(r[1])).reduce((a, b) => a + b), 239);
    expect(doc.sections.last.paragraphs.join(' '), contains('simulated'));
    expect(
        doc.sections.first.paragraphs.first, isNot(contains('were created')));
    expect(
        doc.sections
            .firstWhere((s) => s.title == 'Booking status')
            .paragraphs
            .join(' '),
        contains('FYP appointments by scheduled start'));
  });
  test('export fixture HTML for visual print inspection', () {
    if (!const bool.fromEnvironment('OVERVIEW_PDF_REVIEW')) return;
    final folder = Directory('build/overview-pdf-review')
      ..createSync(recursive: true);
    for (final entry in {
      'populated': fixture(),
      'empty': fixture(empty: true),
      'long': fixture(longRange: true),
      'unavailable': AdminReportingSnapshot.unavailable(query: query),
      'unified': businessSnapshot(support.reportingQuery),
      'twelve-months': fixture(longRange: true, monthCount: 12)
    }.entries) {
      File('${folder.path}/${entry.key}.html').writeAsStringSync(
          reportPrintHtml(buildOverviewPrintDocument(entry.value,
                  generatedAt: DateTime.utc(2026, 12, 10)))
              .replaceFirst('Business performance summary',
                  'Business performance summary — SYNTHETIC LAYOUT REVIEW'));
    }
  });
}
