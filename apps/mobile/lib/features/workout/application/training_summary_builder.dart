import '../domain/routine_attempt.dart';

/// An immutable presentation/export snapshot of persisted routine evidence.
class TrainingExerciseSummary {
  const TrainingExerciseSummary(
      this.index, this.name, this.target, this.actual);
  final int index;
  final String name, target, actual;
}

class TrainingSummarySnapshot {
  TrainingSummarySnapshot(Iterable<TrainingExerciseSummary> exercises)
      : exercises = List.unmodifiable(exercises);
  final List<TrainingExerciseSummary> exercises;
}

class TrainingSummaryBuilder {
  static TrainingSummarySnapshot routine(RoutineAttempt attempt) =>
      TrainingSummarySnapshot(attempt.entries.map((r) => exercise(attempt, r)));

  static TrainingExerciseSummary exercise(
      RoutineAttempt attempt, RoutineExerciseResult result) {
    final e = attempt.routine.exercises[result.index];
    final target = e.durationSeconds != null
        ? 'Target: ${e.sets} sets × ${e.durationSeconds}s'
        : e.reps != null
            ? 'Target: ${e.sets} sets × ${e.reps} reps'
            : 'Target unavailable for this saved workout';
    final String actual;
    // Preserve activity even if the member subsequently skipped the exercise.
    if (result.isTimed && result.guided == null) {
      actual = result.status == RoutineExerciseStatus.skipped
          ? 'Skipped · no activity recorded'
          : 'No activity recorded';
    } else if (result.isTimed) {
      final seconds = (result.guided?.totalActiveMicroseconds ?? 0) ~/ 1000000;
      actual = 'Recorded: ${result.guided?.completedSets ?? 0} timed sets · '
          '${seconds ~/ 60}m ${seconds % 60}s active · form not assessed';
    } else if (result.sessionIds.isNotEmpty) {
      actual = 'Recorded: ${result.fullRepetitions} full reps · '
          '${result.partialRepetitions} partial reps · '
          '${result.trackedDurationMicros ~/ 1000000}s camera-tracked';
    } else if (result.manualSets > 0) {
      actual =
          'Recorded: ${result.manualSets} self-reported sets · repetitions not measured';
    } else {
      actual = result.status == RoutineExerciseStatus.skipped
          ? 'Skipped · no activity recorded'
          : 'No activity recorded';
    }
    return TrainingExerciseSummary(result.index, e.name, target, actual);
  }
}
