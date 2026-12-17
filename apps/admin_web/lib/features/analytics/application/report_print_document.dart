import 'package:gainpath_domain/analytics.dart';
import 'admin_reporting_gateway.dart';

/// Uses the report's existing typed export projection, never parses CSV text.
/// Freezes every cell before the print view opens. Blank lines and schema headers
/// delimit sections; wide tables repeat their identifier in groups of four values.
ReportPrintDocument buildAdminPrintDocument(
    {required String title,
    AdminReportQuery? query,
    DateTime? capturedAt,
    required DateTime generatedAt,
    required List<List<Object?>> rows}) {
  String local(DateTime t) => t
      .toUtc()
      .add(const Duration(hours: 8))
      .toIso8601String()
      .substring(0, 19)
      .replaceFirst('T', ' ');
  String label(String s) => s
      .replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .replaceAll(RegExp(r'\bminor\b', caseSensitive: false), '(MYR)')
      .replaceAll(RegExp(r'\bmicros\b|\bmicroseconds\b', caseSensitive: false),
          'seconds');
  String cell(Object? value, String field) {
    if (value == null || value is num && !value.isFinite) return 'Unavailable';
    if (value is num) {
      if (RegExp(r'minor', caseSensitive: false).hasMatch(field)) {
        return (value / 100).toStringAsFixed(2);
      }
      if (RegExp(r'micros|microseconds', caseSensitive: false).hasMatch(field)) {
        return value == 0
            ? '0'
            : (value / 1000000)
                .toStringAsFixed(6)
                .replaceFirst(RegExp(r'\.?0+$'), '');
      }
      return value is int ? value.toString() : value.toStringAsFixed(2);
    }
    return value
        .toString()
        .replaceAll('MYR minor units', 'MYR; amounts shown in major units');
  }

  bool header(List<Object?> r) =>
      r.length > 1 &&
          r.every((v) => v is String) &&
          [
            'Metric',
            'Malaysia date',
            'Malaysia month',
            'Malaysia day',
            'Malaysia week starting Monday (selected dates only)',
            'Exercise ID',
            'Booking current status',
            'Current status of bookings created in range',
            'Complete scan source',
            'Coverage source',
            'Current cohort',
            'Current tier',
            'Streak length',
            'Branch',
            'Date (MYT)',
            'Issued-cohort status','Reward ID','Game','Earning source','Badge','Scanned sources',
            'Week','Exercise','Tier',
          ].contains(r.first) ||
      r.length == 2 && r.first == 'Coverage' && r.last == 'Count';
  final sections = <ReportPrintSection>[];
  var heading = 'Report details';
  var columns = <String>['Metric / definition', 'Value'];
  var data = <List<String>>[];
  void flush() {
    if (data.isEmpty) return;
    if (columns.length <= 5) {
      sections.add(ReportPrintSection(
          title: heading,
          columns: columns.map(label),
          rows: data,
          weights: columns.length == 2 ? [1, 2] : []));
    } else {
      for (var start = 1; start < columns.length; start += 4) {
        final end = (start + 4).clamp(0, columns.length);
        sections.add(ReportPrintSection(
            title: '$heading (${(start - 1) ~/ 4 + 1})',
            columns: [
              '${label(columns.first)} / row',
              ...columns.sublist(start, end).map(label)
            ],
            rows: [
              for (var i=0;i<data.length;i++) ['${data[i].first}\nRow ${i+1}', ...data[i].sublist(start, end)]
            ]));
      }
    }
    data = [];
  }

  for (final row in rows) {
    if (row.isEmpty) {
      flush();
      columns = ['Metric / definition', 'Value'];
      continue;
    }
    if (row.length == 4 && row.first == 'ID' && row[2] == 'Label') {
      flush();
      heading = '${row[3]} (${row[1]})';
      columns = ['Metric', 'Value'];
      continue;
    }
    if (header(row)) {
      flush();
      columns = row.map((v) => v.toString()).toList();
      heading = columns.first;
      continue;
    }
    if (columns.length == 2 && columns.first.startsWith('Metric') && row.length >= 2) {
      final key = row.first.toString();
      data.add([label(key), row.skip(1).map((v) => cell(v, key)).join(' · ')]);
    } else if (row.length == columns.length) {
      data.add([for (var i = 0; i < row.length; i++)
        if(columns.length==3&&columns[1]=='Metric'&&i==1)label(row[i].toString())
        else cell(row[i],columns.length==3&&columns[1]=='Metric'&&i==2?row[1].toString():columns[i])]);
    } else {
      flush();
      sections.add(ReportPrintSection(
          title: 'Report note',
          paragraphs: [row.map((v) => cell(v, '')).join(' · ')]));
    }
  }
  flush();
  return ReportPrintDocument(
      title: title,
      subject: 'Administrative report snapshot',
      generatedAt: local(generatedAt),
      timeZone: 'Asia/Kuala_Lumpur (UTC+08:00)',
      scope: [
        ReportPrintFact(
            'Date range',
            query == null
                ? 'See source definitions below; no additional date filter applied'
                : '${local(query.range.start).substring(0, 10)} to ${local(query.range.end.subtract(const Duration(microseconds: 1))).substring(0, 10)}'),
        ReportPrintFact(
            'Branch',
            query == null
                ? 'See source definitions below'
                : query.branchId ?? 'Organization-wide'),
        ReportPrintFact(
            'Captured',
            capturedAt == null
                ? 'Source timestamp not supplied; see source definitions'
                : local(capturedAt)),
        const ReportPrintFact('Reading this report',
            'Printed values replace hover details. Unavailable values are not zero. Source definitions and coverage are included below.'),
      ],
      metrics: [],
      sections: sections.isEmpty
          ? [
              ReportPrintSection(
                  title: 'Results', paragraphs: ['No matching records.'])
            ]
          : sections);
}
