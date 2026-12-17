import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_mobile/features/workout/application/training_summary_builder.dart';
import 'package:gainpath_mobile/features/workout/domain/routine_attempt.dart';
import 'package:gainpath_mobile/features/workout/domain/guided_timed_progress.dart';
import 'package:gainpath_domain/workout.dart';
import 'routine_history_ui_test.dart' as fixture;

void main() {
  test('partial timer retains elapsed evidence without implying assessed form',
      () {
    final progress = GuidedTimedProgress(
        runId: 'timer',
        entryId: 'entry',
        entryIndex: 0,
        exerciseId: 'exercise',
        prescription: const TimedPrescription(
            sets: 2, durationSeconds: 30, restSeconds: 60),
        mediaIdentity: 'video',
        updatedAt: DateTime.utc(2026, 12, 4, 0, 0, 5),
        startedAt: DateTime.utc(2026, 12, 4),
        phase: GuidedTimedPhase.working,
        currentSetActiveMicroseconds: 5000000);
    final row = TrainingSummaryBuilder.exercise(
        fixture.attempt(),
        RoutineExerciseResult.timed(
            index: 0,
            status: RoutineExerciseStatus.timerPartial,
            guided: progress));
    expect(row.actual,
        'Recorded: 0 timed sets · 0m 5s active · form not assessed');
  });
  test('unstarted timed exercise does not invent a timer record', () {
    final row = TrainingSummaryBuilder.exercise(
        fixture.attempt(),
        RoutineExerciseResult.timed(
            index: 0, status: RoutineExerciseStatus.skipped));
    expect(row.actual, 'Skipped · no activity recorded');
  });
  test('uses saved targets and separates measured from self-reported work', () {
    final summary = TrainingSummaryBuilder.routine(fixture.attempt());
    expect(summary.exercises.first.target, 'Target: 1 sets × 2 reps');
    expect(summary.exercises.first.actual, contains('2 full reps'));
    expect(summary.exercises.last.actual,
        'Recorded: 2 self-reported sets · repetitions not measured');
    expect(() => summary.exercises.clear(), throwsUnsupportedError);
  });
  test('skipped exercise does not imply measured zero or completed target', () {
    final summary =
        TrainingSummaryBuilder.routine(fixture.attempt(complete: false));
    expect(summary.exercises.first.actual, 'Skipped · no activity recorded');
    expect(summary.exercises.first.target, contains('2 reps'));
  });
}
