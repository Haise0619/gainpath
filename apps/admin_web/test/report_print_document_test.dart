import 'package:flutter/material.dart';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_admin_web/features/analytics/application/admin_reporting_gateway.dart';
import 'package:gainpath_admin_web/features/analytics/application/report_print_document.dart';
import 'package:gainpath_admin_web/features/analytics/presentation/admin/report_print_html.dart';

void main() {
  test(
      'two-column time series use column units, metric tables use metric units',
      () {
    final doc = buildAdminPrintDocument(
        title: 'Revenue',
        generatedAt: DateTime.utc(2026),
        rows: [
          ['Metric', 'Value'],
          ['confirmedMinor', 12345],
          ['trackedMicros', 0],
          [],
          ['Malaysia month', 'Recorded revenue minor'],
          ['2026-12', 12345],
          [],
          ['Malaysia date', 'Metric', 'Value'],
          ['2026-12-05', 'confirmedMinor', 999],
        ]);
    expect(doc.sections[0].rows[0][1], '123.45');
    expect(doc.sections[0].rows[1][1], '0');
    expect(doc.sections[1].rows.single[1], '123.45');
    expect(doc.sections[2].rows.single[2], '9.99');
  });
  test('export actual HTML for synthetic browser print review', () {
    if (!const bool.fromEnvironment('PDF_NATIVE_PREVIEW')) return;
    final now = DateTime.utc(2026, 12, 5, 4);
    final document = buildAdminPrintDocument(
        title: 'Administrative report — synthetic layout preview',
        query: AdminReportQuery(
            range: DateTimeRange(
                start: DateTime.utc(2026, 11, 30, 16),
                end: DateTime.utc(2026, 12, 5, 16))),
        capturedAt: now,
        generatedAt: now,
        rows: [
          [
            'Source',
            'Synthetic fixture only. No production member or financial records.'
          ],
          ['Basis', 'Sandbox receipts; not net revenue, profit or payouts.'],
          ['Recorded receipts minor', 12345],
          ['Average rating', null],
          [],
          [
            'Malaysia date',
            'Branch / coach',
            'Confirmed receipts minor',
            'Bookings',
            'Completed',
            'Cancelled',
            'Tracked micros'
          ],
          for (var i = 0; i < 38; i++)
            [
              '2026-12-${(i % 5 + 1).toString().padLeft(2, '0')}',
              i == 0
                  ? '陈教练 — Kuala Lumpur training and coaching centre with a longer display name'
                  : 'Synthetic coach ${i + 1}',
              12345 + i,
              10 + i,
              8 + i,
              2,
              20000000 + i
            ],
          [],
          ['Metric', 'Value'],
          ['Coverage', 'All fixture records included'],
          ['Unavailable sources', null],
        ]);
    final folder = Directory('../mobile/build/pdf-review')
      ..createSync(recursive: true);
    File('${folder.path}/admin.html')
        .writeAsStringSync(reportPrintHtml(document));
  });
  test('print snapshot preserves scope, values, unavailable data and safe text',
      () {
    final source = <List<Object?>>[
      ['Recorded receipts minor', 12345],
      ['Average rating', null],
      [],
      ['Malaysia date', 'Member', 'Confirmed receipts minor'],
      ['2026-12-05', '<script>alert(1)</script>', 999],
    ];
    final doc = buildAdminPrintDocument(
        title: 'Financial analytics',
        query: AdminReportQuery(
            range: DateTimeRange(
                start: DateTime.utc(2026, 12, 1, 16),
                end: DateTime.utc(2026, 12, 5, 16)),
            branchId: 'branch-1'),
        capturedAt: DateTime.utc(2026, 12, 5),
        generatedAt: DateTime.utc(2026, 12, 5, 4),
        rows: source);
    source.last[2] = 0;
    final html = reportPrintHtml(doc);
    expect(html, contains('123.45'));
    expect(html, contains('9.99'));
    expect(html, contains('Unavailable'));
    expect(html, contains('branch-1'));
    expect(html, contains('2026-12-02 to 2026-12-05'));
    expect(html, contains('&lt;script&gt;alert(1)&lt;&#47;script&gt;'));
    expect(html, isNot(contains('<script>alert(1)</script>')));
    expect(html, contains('table-header-group'));
    expect(html, contains('document.fonts.ready'));
  });
  test('wide data is split into readable tables with repeated row identifiers',
      () {
    final doc = buildAdminPrintDocument(
        title: 'Fitness',
        query: AdminReportQuery(
            range: DateTimeRange(
                start: DateTime.utc(2026), end: DateTime.utc(2027))),
        capturedAt: DateTime.utc(2026),
        generatedAt: DateTime.utc(2026),
        rows: [
          ['Malaysia date', 'A', 'B', 'C', 'D', 'E', 'F'],
          ['2026-12-05', 1, 2, 3, 4, 5, 6]
        ]);
    expect(doc.sections.length, 2);
    expect(doc.sections.every((s) => s.columns.length <= 5), isTrue);
    expect(
        doc.sections.every((s) => s.rows.single.first == '2026-12-05\nRow 1'),
        isTrue);
  });
}
