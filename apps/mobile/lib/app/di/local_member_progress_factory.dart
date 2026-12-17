import '../../infrastructure/firebase/firebase_fyp_progress_repository.dart';
import '../../infrastructure/firebase/firebase_fyp_dataset.dart';
import 'package:gainpath_domain/gainpath_domain.dart' show SessionScope;
import '../../features/analytics/data/local_member_progress_repository.dart';
import '../../features/analytics/domain/local_member_progress_repository.dart';
import '../../features/workout/domain/workout_contracts.dart';
import '../../features/workout/domain/real_workout_sync.dart';
import 'workout_store_factory.dart';
import 'program_store_factory.dart';
import 'real_workout_sync_store_factory.dart';
import '../../features/workout/domain/routine_journey.dart';

Future<LocalMemberProgressRepository> createLocalMemberProgressRepository(
    SessionScope scope, SessionScope? Function() activeScope,
    {Future<WorkoutSessionStore> Function(SessionScope) storeFactory =
        createWorkoutStore,
    Future<RealWorkoutSyncStore> Function(SessionScope) syncStoreFactory =
        createRealWorkoutSyncStore,
    Future<RoutineJourneyStore> Function(SessionScope) routineStoreFactory =
        createRoutineJourneyStore}) async {
  if (scope.datasetScope != null) {
    return FirebaseFypProgressRepository(
        firebaseFypDatasetTransport(scope, () => activeScope() == scope));
  }
  final workoutStore = await storeFactory(scope);
  RealWorkoutSyncStore syncStore;
  try {
    syncStore = await syncStoreFactory(scope);
  } catch (_) {
    syncStore = _UnreadableSyncStore(scope);
  }
  RoutineJourneyStore routineStore;
  try {
    routineStore = await routineStoreFactory(scope);
  } catch (_) {
    routineStore = _UnreadableRoutineStore(scope);
  }
  return StoredLocalMemberProgressRepository(
      scope: scope,
      workoutStore: workoutStore,
      syncStore: syncStore,
      routineStore: routineStore,
      loadProgramJournal: () async =>
          (await createProgramEnrollmentStore(scope)).load(),
      activeScope: activeScope);
}

/// Missing status storage is unknown, never an invented empty upload queue.
class _UnreadableSyncStore implements RealWorkoutSyncStore {
  _UnreadableSyncStore(this.scope);
  @override
  final SessionScope scope;
  @override
  Future<T> exclusive<T>(Future<T> Function() action) => action();
  @override
  Future<RealWorkoutSyncState> read() =>
      Future.error(StateError('Upload status storage unavailable'));
  @override
  Future<void> write(RealWorkoutSyncState state) =>
      Future.error(UnsupportedError('Read-only progress'));
}

class _UnreadableRoutineStore implements RoutineJourneyStore {
  _UnreadableRoutineStore(this.scope);
  @override
  final SessionScope scope;
  @override
  Future<List<RoutineCheckpoint>> load() =>
      Future.error(StateError('Routine storage unavailable'));
  @override
  Future<void> save(RoutineCheckpoint checkpoint) =>
      Future.error(UnsupportedError('Read-only progress'));
}
