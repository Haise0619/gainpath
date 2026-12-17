import 'package:flutter_test/flutter_test.dart';
import 'dart:convert';
import 'dart:io';
import 'package:gainpath_domain/analytics.dart';
import 'package:gainpath_mobile/features/analytics/domain/member_workout_report.dart';
import 'package:gainpath_mobile/features/analytics/domain/local_member_progress_repository.dart';
import 'member_workout_report_test.dart' as fixture;

void main() {
  test('native renderer review fixtures use the actual report payload', () {
    if (!const bool.fromEnvironment('PDF_NATIVE_PREVIEW')) return;
    final folder = Directory('build/pdf-review')..createSync(recursive: true);
    final empty = MemberWorkoutReport.build(
        scope: fixture.reportScope,
        source: LocalMemberProgressSnapshot(
            records: [], attempts: [], routineHistoryAvailable: true),
        filter: WorkoutReportFilter.all(),
        asOf: DateTime.utc(2026, 12, 5, 4));
    File('${folder.path}/empty.json')
        .writeAsStringSync(jsonEncode(empty.toDocument().layout!.toJson()));
    for (final count in [1, 36]) {
      final r = fixture.makeReport([
        for (var i = 0; i < count; i++)
          fixture.reportRecord(
              'capture-$i', fixture.reportNow.subtract(Duration(days: i)),
              score: i % 3 == 0 ? null : 80 + i % 10)
      ]);
      final original = r.toDocument().layout!;
      final layout = ReportPrintDocument(
          title: original.title,
          subject: 'Synthetic layout review fixture - $count captures',
          generatedAt: original.generatedAt,
          timeZone: original.timeZone,
          scope: original.scope,
          metrics: original.metrics,
          sections: [
            ...original.sections,
            ReportPrintSection(
                title: 'Training check-in layout stress test',
                paragraphs: [
                  'Synthetic text only. This page checks wrapping and table continuation.'
                ],
                columns: [
                  'Workout',
                  'Difficulty',
                  'Training note'
                ],
                weights: [
                  1,
                  .6,
                  2.4
                ],
                rows: [
                  [
                    'Long exercise name for a multi-page export',
                    '7 / 10',
                    List.filled(count == 1 ? 3 : 120,
                            'I followed the planned session and recorded a reflection for future comparison.')
                        .join(' ')
                  ]
                ])
          ]);
      File('${folder.path}/${count == 1 ? 'member' : 'dense'}.json')
          .writeAsStringSync(jsonEncode(layout.toJson()));
    }
  });
  test(
      'PDF structure preserves selected scope and separates unavailable evidence',
      () {
    final report = fixture.makeReport(
        [fixture.reportRecord('camera', fixture.reportNow, score: null)]);
    final layout = report.toDocument().layout!;
    expect(layout.title, 'Training report');
    expect(layout.timeZone, 'Asia/Kuala_Lumpur (UTC+08:00)');
    expect(layout.scope.map((f) => f.value), contains('All time'));
    expect(
        layout.sections.map((s) => s.title),
        containsAll([
          'Workout results',
          'Measured activity by date',
          'Form assessments',
          'Notes and limitations'
        ]));
    expect(
        layout.sections
            .where((s) => s.title == 'Workout results')
            .single
            .rows
            .expand((r) => r)
            .join(' '),
        contains('Target:'));
    expect(
        layout.sections
            .where((s) => s.title == 'Form assessments')
            .single
            .rows
            .expand((r) => r),
        contains('Unavailable'));
    expect(() => layout.sections.clear(), throwsUnsupportedError);
  });
}
