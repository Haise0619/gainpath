import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_mobile/features/analytics/application/member_measurements_repository.dart';
import 'package:gainpath_mobile/features/analytics/application/workout_check_in_report_loader.dart';
import 'member_measurements_repository_test.dart' show Drafts;
import 'member_workout_report_test.dart' as fixture;

void main() {
  final report = fixture
      .makeReport([fixture.reportRecord('standalone', fixture.reportNow)]);
  test('reads saved reflections using canonical hashed workout identities',
      () async {
    final ids = <String>[];
    final loader = WorkoutCheckInReportLoader(
        isCurrent: () => true,
        repository: () async => MemberMeasurementsRepository(
            organizationId: 'gym',
            isCurrent: () => true,
            drafts: Drafts(),
            call: (data) async {
              expect(data['action'], 'checkInStatus');
              final id = data['workoutId'] as String;
              ids.add(id);
              return {
                'schemaVersion': 1,
                'checkIn': {
                  'workoutId': id,
                  'effort': 7,
                  'note': 'Steady progress'
                }
              };
            }));
    final result = await loader.load(report);
    expect(ids,
        contains(sha256.convert(utf8.encode('session:standalone')).toString()));
    expect(
        result.rows.every((r) => r[1] == '7 / 10' && r[2] == 'Steady progress'),
        isTrue);
  });
  test('unavailable reads are distinct from absent check-ins and bounded',
      () async {
    final loader = WorkoutCheckInReportLoader(
        isCurrent: () => true,
        readTimeout: const Duration(milliseconds: 5),
        totalTimeout: const Duration(milliseconds: 15),
        repository: () async => MemberMeasurementsRepository(
            organizationId: 'gym',
            isCurrent: () => true,
            drafts: Drafts(),
            call: (_) => Completer<Map<String, dynamic>>().future));
    final result = await loader.load(report);
    expect(result.paragraphs.join(' '), contains('reads unavailable'));
    expect(result.paragraphs.join(' '),
        isNot(contains('No saved check-ins were found')));
  });
  test('account changes reject delayed reflection results', () async {
    var current = true;
    final response = Completer<Map<String, dynamic>>();
    final loader = WorkoutCheckInReportLoader(
        isCurrent: () => current,
        repository: () async => MemberMeasurementsRepository(
            organizationId: 'gym',
            isCurrent: () => current,
            drafts: Drafts(),
            call: (_) => response.future));
    final result = loader.load(report);
    final expectation = expectLater(result, throwsStateError);
    await Future<void>.delayed(Duration.zero);
    current = false;
    response.complete({'schemaVersion': 1});
    await expectation;
  });
  test('export timestamp is separate from history snapshot time', () {
    final exported = DateTime.utc(2026, 12, 5, 4, 30);
    final doc = report.toDocument(generatedAt: exported);
    expect(doc.layout!.generatedAt, '2026-12-05 12:30:00');
    expect(report.asOf, fixture.reportNow);
  });
}
