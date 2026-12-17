import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/analytics.dart';
import 'package:gainpath_domain/gainpath_domain.dart';
import 'package:gainpath_mobile/features/analytics/presentation/member/goal_comparison_report.dart';
import 'goal_comparison_report_test.dart' show Targets;
import 'support/fitness_profile_fake.dart';

void main() {
  testWidgets(
      'weight target uses latest dated measurement instead of initial profile',
      (tester) async {
    final targets = Targets()
      ..values = [
        NumericFitnessGoal(
            id: 'weight',
            category: NumericGoalCategory.bodyWeight,
            targetValue: 60,
            status: NumericGoalStatus.active,
            revision: 1,
            createdAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026))
      ];
    final profile = FakeProfileGateway().repository(targets.scope);
    await profile.save(sampleProfile());
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: GoalComparisonReport(
                repository: targets,
                progress: calculateLocalMemberProgress(
                    scope: targets.scope,
                    records: [],
                    asOf: DateTime.utc(2026, 12, 8)),
                profileRepository: profile,
                isCurrent: () => true,
                compact: true,
                loadLatestMeasurement: () async => MemberMeasurement(
                    id: 'new',
                    weightGrams: 63400,
                    measuredAtMillis:
                        DateTime.utc(2026, 12, 8).millisecondsSinceEpoch,
                    recordedAtMillis:
                        DateTime.utc(2026, 12, 8).millisecondsSinceEpoch)))));
    await tester.pumpAndSettle();
    expect(find.text('Current: 63.4 kg'), findsOneWidget);
    expect(find.textContaining('Latest recorded weight'), findsOneWidget);
    expect(find.text('Current: 65.0 kg'), findsNothing);
  });
  for (final fails in [false, true]) {
    testWidgets(
        'weight history ${fails ? "failure stays unavailable" : "empty falls back to labeled profile"}',
        (tester) async {
      final targets = Targets()
        ..values = [
          NumericFitnessGoal(
              id: 'weight',
              category: NumericGoalCategory.bodyWeight,
              targetValue: 60,
              status: NumericGoalStatus.active,
              revision: 1,
              createdAt: DateTime.utc(2026),
              updatedAt: DateTime.utc(2026))
        ];
      final profile = FakeProfileGateway().repository(targets.scope);
      await profile.save(sampleProfile());
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: GoalComparisonReport(
                  repository: targets,
                  progress: calculateLocalMemberProgress(
                      scope: targets.scope,
                      records: [],
                      asOf: DateTime.utc(2026, 12, 8)),
                  profileRepository: profile,
                  isCurrent: () => true,
                  compact: true,
                  loadLatestMeasurement: () async {
                    if (fails) throw StateError('offline');
                    return null;
                  }))));
      await tester.pumpAndSettle();
      expect(find.text(fails ? 'Current: unavailable' : 'Current: 65.0 kg'),
          findsOneWidget);
      expect(
          find.textContaining(fails
              ? 'Recorded weight unavailable'
              : 'measurement date unavailable'),
          findsOneWidget);
      expect(find.textContaining('Latest recorded weight'), findsNothing);
    });
  }
}
