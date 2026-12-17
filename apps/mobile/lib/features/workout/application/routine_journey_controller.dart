import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:gainpath_domain/gainpath_domain.dart' show SessionScope;
import 'package:gainpath_domain/workout.dart' show ExerciseTrackingCapability;
import '../domain/exercise_tracker_dispatcher.dart';
import '../domain/published_routine_view.dart';
import '../domain/routine_journey.dart';
import '../domain/routine_attempt.dart';
import '../domain/workout_contracts.dart';
import '../domain/guided_timed_progress.dart';
import '../domain/routine_plan_signature.dart';
import '../domain/program_enrollment.dart';
import '../domain/exercise_execution_resolver.dart';
import 'package:gainpath_domain/workout.dart'
    show ExerciseExecutionMode, TimedPrescription;

class RoutineJourneyController extends ChangeNotifier {
  RoutineJourneyController(
      {required this.scope,
      required this.activeScope,
      required this.routine,
      required this.store,
      required this.workouts,
      this.trackers = const ExerciseTrackerDispatcher(),
      this.programStore,
      required this.newId}) {
    if (store.scope != scope ||
        workouts.scope != scope ||
        (programStore != null && programStore!.scope != scope)) {
      throw ArgumentError('Routine account mismatch');
    }
  }
  final SessionScope scope;
  final SessionScope? Function() activeScope;
  final PublishedRoutine routine;
  final RoutineJourneyStore store;
  final WorkoutRepository workouts;
  final ProgramEnrollmentStore? programStore;
  final ExerciseTrackerDispatcher trackers;
  final String Function() newId;
  RoutineCheckpoint? _checkpoint;
  List<WorkoutSessionSummary> _history = [];
  bool _disposed = false;
  bool busy = false;
  String? error;
  int day = 1;
  int? _scheduledDay;
  String? _scheduledAttemptId;
  bool get isScheduled => _scheduledDay != null;
  Future<void> _tail = Future.value();
  bool get authorized => !_disposed && activeScope() == scope;
  RoutineCheckpoint? get checkpoint => authorized ? _checkpoint : null;
  List<int> get days => _scheduledDay != null
      ? [_scheduledDay!]
      : (routine.exercises.map((e) => e.dayNumber).toSet().toList()..sort());
  List<int> get dayIndices => [
        for (var i = 0; i < routine.exercises.length; i++)
          if (routine.exercises[i].dayNumber == day) i
      ];
  int get selectedIndex => checkpoint?.selectedIndex ?? dayIndices.first;
  String get _signature => routinePlanSignature(routine);
  bool isTimed(int index) =>
      routine.exercises[index].executionMode ==
      ExerciseExecutionMode.videoGuidedTimed;
  ResolvedExerciseExecution executionFor(int index) =>
      ExerciseExecutionResolver(dispatcher: trackers)
          .resolve(scope: scope, exercise: routine.exercises[index]);

  void _guard() {
    if (!authorized) throw StateError('Routine account is no longer active');
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<T> _run<T>(Future<T> Function() action) {
    final result = _tail.then((_) async {
      _guard();
      busy = true;
      error = null;
      _notify();
      try {
        return await action();
      } catch (_) {
        if (authorized) {
          error = !isScheduled &&
                  _checkpoint?.expiredFreeDraftAt(DateTime.now()) == true
              ? 'This free workout expired. Return to Workout to start again.'
              : 'Routine progress could not be saved. Retry before continuing.';
        }
        rethrow;
      } finally {
        busy = false;
        _notify();
      }
    });
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<void> _save(RoutineCheckpoint next) async {
    _guard();
    final current = _checkpoint;
    final now = DateTime.now();
    if (!isScheduled &&
        (next.expiredFreeDraftAt(now) ||
            (current?.id == next.id && current!.expiredFreeDraftAt(now)))) {
      throw StateError('This free workout expired. Start a new workout.');
    }
    next = next.copyWith(attempt: _snapshot(next));
    if (store case final RevisionedRoutineJourneyStore revisioned) {
      await revisioned.saveRevision(next,
          expectedUpdatedAtMicros:
              _checkpoint?.id == next.id ? _checkpoint!.updatedAtMicros : null);
    } else {
      await store.save(next);
    }
    _guard();
    _checkpoint = next;
  }

  Future<void> openDay(int selectedDay) => isScheduled
      ? openProgramAttempt(_scheduledAttemptId!, selectedDay)
      : _run(() => _openDay(selectedDay));
  Future<void> openLatest() => isScheduled
      ? openProgramAttempt(_scheduledAttemptId!, _scheduledDay!)
      : _run(() async {
          final now = DateTime.now();
          final checkpoints = (await _freeCheckpoints())
              .where((c) => !c.startedBeforeMalaysiaDay(now))
              .toList();
          await _openDay(
              checkpoints.isEmpty ? days.first : checkpoints.first.day,
              checkpoints);
        });

  Future<List<RoutineCheckpoint>> _freeCheckpoints() async {
    final checkpoints = await store.load();
    final scheduledIds =
        (await programStore?.load())?.scheduledAttemptIds ?? const <String>{};
    _guard();
    final now = DateTime.now();
    return checkpoints
        .where((checkpoint) =>
            checkpoint.scope == scope &&
            checkpoint.routineId == routine.id &&
            checkpoint.planSignature == _signature &&
            days.contains(checkpoint.day) &&
            !scheduledIds.contains(checkpoint.id) &&
            !checkpoint.expiredFreeDraftAt(now))
        .toList()
      ..sort((a, b) => b.updatedAtMicros.compareTo(a.updatedAtMicros));
  }

  Future<void> _openDay(int selectedDay,
      [List<RoutineCheckpoint>? compatible]) async {
    if (!days.contains(selectedDay)) throw ArgumentError('Unknown routine day');
    day = selectedDay;
    _checkpoint = null;
    _history = [];
    final candidates = compatible ?? await _freeCheckpoints();
    final now = DateTime.now();
    final existing = candidates.where((checkpoint) =>
        checkpoint.day == day && !checkpoint.startedBeforeMalaysiaDay(now));
    _guard();
    if (existing.isEmpty) {
      await _newAttempt();
    } else {
      _checkpoint = existing.first;
    }
    await _reload();
    // Reopening a day must rank after the other days even during a clock tie
    // or rollback. Completion dates and measured session times stay intact.
    final latest = candidates.isEmpty ? 0 : candidates.first.updatedAtMicros;
    await _save(_checkpoint!.copyWith(updatedAtMicros: latest + 1));
  }

  Future<void> _newAttempt({String? id}) => _save(RoutineCheckpoint(
      id: id ?? newId(),
      scope: scope,
      routineId: routine.id,
      planSignature: _signature,
      day: day,
      selectedIndex: dayIndices.first,
      startedAtMicros: DateTime.now().toUtc().microsecondsSinceEpoch,
      updatedAtMicros: DateTime.now().toUtc().microsecondsSinceEpoch));
  Future<void> startNewAttempt() => _run(() async {
        if (isScheduled) {
          throw StateError(
              'Return to the program to choose another scheduled day');
        }
        await _newAttempt();
        await _reload();
      });
  Future<void> refresh({bool completeRoutine = false}) => _run(() async {
        await _reload();
        if (completeRoutine && allTargetsCompleted && !_checkpoint!.finished) {
          await _save(_checkpoint!.copyWith(finished: true));
        }
      });

  Future<void> _reload() async {
    final records = await workouts.loadHistory();
    _guard();
    _history = records
        .map((e) => e.summary)
        .where((s) =>
            s.scope == scope &&
            s.provenance == WorkoutProvenance.realCamera &&
            s.poseMetrics != null)
        .toList();
    final current = _checkpoint!;
    final sessions = {...current.sessions};
    final pending = {...current.pending};
    var changed = false;
    for (final e in current.pending.entries) {
      if (!dayIndices.contains(e.key)) {
        throw StateError('Checkpoint day mismatch');
      }
      final matches = _history.where((s) =>
          s.sessionId == e.value &&
          s.exerciseId == routine.exercises[e.key].exerciseId &&
          s.poseMetrics!.publishedRoutineId == routine.id);
      if (matches.isEmpty) continue;
      if (sessions.entries
          .any((row) => row.key != e.key && row.value.contains(e.value))) {
        throw StateError('Capture already belongs to another routine entry');
      }
      sessions[e.key] = {...?sessions[e.key], e.value}.toList();
      pending.remove(e.key);
      changed = true;
    }
    if (changed) {
      await _save(current.copyWith(sessions: sessions, pending: pending));
      await _advance();
    }
  }

  ExerciseTrackerResolution trackingFor(int index) => trackers.resolve(
      organizationId: scope.organizationId,
      exerciseId: routine.exercises[index].exerciseId);
  ExerciseTrackingCapability capabilityFor(int index) =>
      trackingFor(index).capability;
  bool supportsTracking(int index) => capabilityFor(index).hasPoseTracking;
  bool perArmTargetsFor(int index) =>
      trackingFor(index).tracker == ExerciseTracker.sideViewCurl;
  String targetsFor(int index) {
    final e = routine.exercises[index];
    if (isTimed(index))
      return '${e.sets} sets · ${e.durationSeconds}s per set · ${e.restSeconds}s rest';
    if ((trackingFor(index).tracker == ExerciseTracker.frontViewShoulderPress ||
        trackingFor(index).tracker == ExerciseTracker.frontViewLateralRaise)) {
      return '${e.sets} sets · ${e.reps} reps per set · both arms together';
    }
    return '${e.sets} sets · ${e.reps} reps${perArmTargetsFor(index) ? ' per arm' : ''} per set';
  }

  int manualSetsFor(int index) => authorized && dayIndices.contains(index)
      ? (checkpoint?.manualSets[index] ?? 0)
          .clamp(0, routine.exercises[index].sets)
      : 0;
  int get selfReportedSets =>
      dayIndices.fold(0, (sum, index) => sum + manualSetsFor(index));
  List<WorkoutSessionSummary> sessionsFor(int index) =>
      _sessionsFor(index, checkpoint);
  List<WorkoutSessionSummary> _sessionsFor(
      int index, RoutineCheckpoint? value) {
    if (!authorized || !dayIndices.contains(index)) return const [];
    final ids = value?.sessions[index] ?? const <String>[];
    return _history
        .where((s) =>
            ids.contains(s.sessionId) &&
            s.exerciseId == routine.exercises[index].exerciseId &&
            s.poseMetrics?.publishedRoutineId == routine.id)
        .toList();
  }

  List<WorkoutSessionSummary> get measuredSessions {
    if (!authorized) return const [];
    return {
      for (final i in dayIndices)
        for (final s in sessionsFor(i)) s.sessionId: s
    }.values.toList();
  }

  int get fullRepetitions =>
      measuredSessions.fold(0, (sum, s) => sum + s.repetitions);
  int get partialRepetitions => measuredSessions.fold(
      0, (sum, s) => sum + (s.poseMetrics?.partialRepetitions ?? 0));
  int get trackedDurationMicros =>
      measuredSessions.fold(0, (sum, s) => sum + s.trackedDurationMicros);
  int get guidedDurationMicros =>
      checkpoint?.guidedProgress.values
          .fold<int>(0, (n, g) => n + g.totalActiveMicroseconds) ??
      0;
  int get completedExercises => !authorized
      ? 0
      : dayIndices
          .where((index) => {
                RoutineExerciseStatus.completed,
                RoutineExerciseStatus.selfReportedCompleted,
                RoutineExerciseStatus.timerCompleted
              }.contains(statusFor(index)))
          .length;
  bool get allTargetsCompleted =>
      authorized &&
      dayIndices.isNotEmpty &&
      completedExercises == dayIndices.length;
  RoutineExerciseStatus statusFor(int index) => _statusFor(index, checkpoint);
  RoutineExerciseStatus _statusFor(int index, RoutineCheckpoint? value) {
    final sessions = _sessionsFor(index, value), e = routine.exercises[index];
    if (isTimed(index)) {
      final g = value?.guidedProgress[index];
      if (g?.completed == true) return RoutineExerciseStatus.timerCompleted;
      if (value?.skipped.contains(index) == true)
        return RoutineExerciseStatus.skipped;
      return g?.startedAt != null
          ? RoutineExerciseStatus.timerPartial
          : RoutineExerciseStatus.notStarted;
    }
    final manualSets = (value?.manualSets[index] ?? 0).clamp(0, e.sets);
    if (sessions.any((s) =>
        s.poseMetrics?.curlArms?.completes(e.sets, e.reps!) ??
        (s.repetitions >= e.sets * e.reps!))) {
      return RoutineExerciseStatus.completed;
    }
    if (value?.skipped.contains(index) == true) {
      return RoutineExerciseStatus.skipped;
    }
    if (manualSets > 0) {
      return manualSets >= e.sets
          ? RoutineExerciseStatus.selfReportedCompleted
          : RoutineExerciseStatus.selfReportedPartial;
    }
    if (value?.reviewed.contains(index) == true && !supportsTracking(index)) {
      return RoutineExerciseStatus.instructionsReviewed;
    }
    return sessions.isEmpty
        ? RoutineExerciseStatus.notStarted
        : RoutineExerciseStatus.partial;
  }

  bool _handled(int index) => {
        RoutineExerciseStatus.completed,
        RoutineExerciseStatus.selfReportedCompleted,
        RoutineExerciseStatus.timerCompleted,
        RoutineExerciseStatus.skipped
      }.contains(statusFor(index));
  List<int> get unfinishedIndices =>
      dayIndices.where((i) => !_handled(i)).toList();
  Future<void> select(int index) => _run(() async {
        if (!dayIndices.contains(index)) {
          throw ArgumentError('Exercise not in selected day');
        }
        await _save(
            _checkpoint!.copyWith(selectedIndex: index, finished: false));
      });
  Future<void> _advance() async {
    final remaining = unfinishedIndices;
    if (remaining.isNotEmpty) {
      await _save(_checkpoint!.copyWith(selectedIndex: remaining.first));
    }
  }

  Future<String> prepareCapture(int index) => _run(() async {
        if (!dayIndices.contains(index) || !supportsTracking(index)) {
          throw StateError('Exercise is instructional only');
        }
        await _reload();
        final id = newId();
        await _save(_checkpoint!.copyWith(
            selectedIndex: index,
            finished: false,
            pending: {..._checkpoint!.pending, index: id},
            skipped: {..._checkpoint!.skipped}..remove(index)));
        return id;
      });
  Future<void> reviewInstructions(int index) => _run(() async {
        if (!dayIndices.contains(index) ||
            supportsTracking(index) ||
            isTimed(index)) {
          throw StateError('Not an instructional exercise');
        }
        await _save(_checkpoint!.copyWith(
            reviewed: {..._checkpoint!.reviewed, index},
            skipped: {..._checkpoint!.skipped}..remove(index)));
        await _advance();
      });
  Future<void> skip(int index) => _run(() async {
        if (!dayIndices.contains(index)) {
          throw ArgumentError('Exercise not in selected day');
        }
        if (isTimed(index) &&
            _checkpoint!.guidedProgress[index]?.completed == true) return;
        await _save(
            _checkpoint!.copyWith(skipped: {..._checkpoint!.skipped, index}));
        await _advance();
      });
  Future<void> markManualSet(int index) => _run(() async {
        if (!dayIndices.contains(index) ||
            supportsTracking(index) ||
            isTimed(index)) {
          throw StateError('Exercise is not manual');
        }
        final sets = manualSetsFor(index);
        if (sets >= routine.exercises[index].sets) return;
        await _save(_checkpoint!.copyWith(
            finished: false,
            manualSets: {..._checkpoint!.manualSets, index: sets + 1},
            skipped: {..._checkpoint!.skipped}..remove(index)));
        if (sets + 1 == routine.exercises[index].sets) await _advance();
      });
  Future<void> undoManualSet(int index) => _run(() async {
        if (!dayIndices.contains(index) ||
            supportsTracking(index) ||
            isTimed(index)) {
          throw StateError('Exercise is not manual');
        }
        final sets = manualSetsFor(index);
        if (sets == 0) return;
        await _save(_checkpoint!.copyWith(
            finished: false,
            selectedIndex: index,
            manualSets: {..._checkpoint!.manualSets, index: sets - 1},
            skipped: {..._checkpoint!.skipped}..remove(index)));
      });
  Future<void> finish() => _run(() async {
        await _reload();
        await _save(_checkpoint!.copyWith(finished: true));
      });
  Future<void> resume() => _run(() async {
        if (allTargetsCompleted && _checkpoint!.finished) return;
        await _save(_checkpoint!.copyWith(finished: false, skipped: {}));
        await _advance();
      });
  RoutineAttempt _snapshot(RoutineCheckpoint value) => RoutineAttempt(
          id: value.id,
          scope: scope,
          routine: value.attempt?.routine ?? routine,
          day: value.day,
          finished: value.finished,
          startedAtMicros: value.startedAtMicros,
          finishedAtMicros: !value.finished || value.startedAtMicros == null
              ? null
              : value.attempt?.finishedAtMicros ?? value.updatedAtMicros,
          updatedAtMicros: value.updatedAtMicros,
          entries: [
            for (final i in dayIndices)
              if (isTimed(i))
                RoutineExerciseResult.timed(
                    index: i,
                    status: _statusFor(i, value),
                    guided: value.guidedProgress[i])
              else
                RoutineExerciseResult(
                    index: i,
                    status: _statusFor(i, value),
                    sessionIds: List.unmodifiable(
                        _sessionsFor(i, value).map((s) => s.sessionId)),
                    fullRepetitions: _sessionsFor(i, value)
                        .fold(0, (n, s) => n + s.repetitions),
                    partialRepetitions: _sessionsFor(i, value).fold(0,
                        (n, s) => n + (s.poseMetrics?.partialRepetitions ?? 0)),
                    trackedDurationMicros: _sessionsFor(i, value)
                        .fold(0, (n, s) => n + s.trackedDurationMicros),
                    manualSets: (value.manualSets[i] ?? 0)
                        .clamp(0, routine.exercises[i].sets))
          ]);

  Future<GuidedTimedProgress> prepareGuidedSession(int index) => _run(() async {
        if (!dayIndices.contains(index) ||
            executionFor(index).kind != ExerciseExecutionKind.timed)
          throw StateError('Timed exercise is unavailable');
        final old = _checkpoint!.guidedProgress[index];
        if (old != null) {
          if (_checkpoint!.skipped.contains(index))
            await _save(_checkpoint!.copyWith(
                selectedIndex: index,
                finished: false,
                skipped: {..._checkpoint!.skipped}..remove(index)));
          return old;
        }
        final e = routine.exercises[index];
        final progress = GuidedTimedProgress(
            runId: newId(),
            entryId: e.entryId,
            entryIndex: index,
            exerciseId: e.exerciseId,
            prescription: e.prescription as TimedPrescription,
            mediaIdentity: guidedTimedMediaIdentity(
                videoUrl: e.videoUrl!,
                mediaRevision: e.mediaRevision!,
                mediaGeneration: e.mediaGeneration!),
            updatedAt: DateTime.now().toUtc());
        await _save(_checkpoint!.copyWith(
            selectedIndex: index,
            finished: false,
            guidedProgress: {..._checkpoint!.guidedProgress, index: progress},
            skipped: {..._checkpoint!.skipped}..remove(index)));
        return progress;
      });

  Future<void> saveGuidedProgress(int index, GuidedTimedProgress progress) =>
      _run(() async {
        if (!dayIndices.contains(index) || !isTimed(index))
          throw StateError('Not a timed routine entry');
        progress.validate();
        final old = _checkpoint!.guidedProgress[index],
            e = routine.exercises[index];
        if (old == null ||
            progress.runId != old.runId ||
            progress.entryId != e.entryId ||
            progress.entryIndex != index ||
            progress.exerciseId != e.exerciseId ||
            progress.mediaIdentity != old.mediaIdentity ||
            jsonEncode(progress.prescription.toJson()) !=
                jsonEncode(e.prescription.toJson()) ||
            progress.totalActiveMicroseconds < old.totalActiveMicroseconds ||
            old.completed && !progress.completed ||
            progress.updatedAt.isBefore(old.updatedAt))
          throw StateError(
              'Timed progress does not match this routine attempt');
        await _save(_checkpoint!.copyWith(
            finished: false,
            guidedProgress: {..._checkpoint!.guidedProgress, index: progress}));
        if (progress.completed) await _advance();
      });

  Future<void> openAttempt(String id) => _run(() async {
        if (isScheduled && id != _scheduledAttemptId) {
          throw StateError('This program day is linked to a different attempt');
        }
        final candidates =
            isScheduled ? await store.load() : await _freeCheckpoints();
        final matches = candidates.where((v) =>
            v.id == id &&
            v.scope == scope &&
            v.routineId == routine.id &&
            v.planSignature == _signature);
        _guard();
        if (matches.length != 1) throw StateError('Saved attempt unavailable');
        _checkpoint = matches.single;
        day = _checkpoint!.day;
        await _reload();
      });

  /// Program slots persist their attempt identity before opening this route.
  /// Reopening a slot can only resume that same attempt, never another day's.
  Future<void> openProgramAttempt(String id, int selectedDay) => _run(() async {
        if (isScheduled &&
            (id != _scheduledAttemptId || selectedDay != _scheduledDay)) {
          throw StateError('Scheduled routine attempt is already pinned');
        }
        if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(id) ||
            !days.contains(selectedDay)) {
          throw ArgumentError('Invalid scheduled routine attempt');
        }
        final matches = (await store.load()).where((v) => v.id == id).toList();
        _guard();
        _scheduledDay = selectedDay;
        _scheduledAttemptId = id;
        day = selectedDay;
        if (matches.isEmpty) {
          _checkpoint = null;
          _history = [];
          await _newAttempt(id: id);
        } else {
          final value = matches.single;
          if (value.scope != scope ||
              value.routineId != routine.id ||
              value.planSignature != _signature ||
              value.day != selectedDay) {
            throw StateError(
                'Scheduled routine attempt does not match its plan');
          }
          _checkpoint = value;
        }
        await _reload();
      });
  int? get nextDay => days.where((d) => d > day).firstOrNull;
  Future<void> startNextDay() => _run(() async {
        final next = nextDay;
        if (!allTargetsCompleted || !_checkpoint!.finished || next == null) {
          throw StateError('Complete this day before starting the next day');
        }
        // Existing unfinished work on the next day is resumed rather than replaced.
        await _openDay(next);
        if (_checkpoint!.finished) await _newAttempt();
      });
  void accountChanged() {
    if (!authorized) {
      _history = [];
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
