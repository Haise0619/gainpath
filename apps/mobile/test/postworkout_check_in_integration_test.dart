import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_data/gainpath_data.dart';
import 'package:gainpath_identity/gainpath_identity.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:gainpath_mobile/features/workout/application/routine_journey_controller.dart';
import 'package:gainpath_mobile/features/workout/data/workout_session_repository.dart';
import 'package:gainpath_mobile/features/workout/domain/routine_journey.dart';
import 'package:gainpath_mobile/features/workout/presentation/member/routine_journey_screen.dart';
import 'package:gainpath_mobile/features/workout/presentation/member/workout_result_screen.dart';
import 'package:gainpath_mobile/features/workout/presentation/member/workout_check_in_card.dart';
import 'routine_journey_controller_test.dart' as support;
import 'package:gainpath_mobile/app/routing/real_squat_route.dart';

class FailingJourneyStore extends support.MemoryJourneyStore {
  FailingJourneyStore(super.scope);
  bool fail = false;
  @override
  Future<void> save(RoutineCheckpoint value) async {
    if (fail) throw StateError('disk unavailable');
    await super.save(value);
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  late AuthBloc auth;
  setUp(() async {
    auth = AuthBloc(repository: InMemoryAuthRepository());
    await Future<void>.delayed(Duration.zero);
    auth.add(const LoginSubmitted(
        email: 'member@example.com', password: 'password123'));
    await auth.stream.firstWhere((s) => s.status == AuthStatus.signedIn);
  });
  tearDown(() => auth.close());
  Widget host(Widget child) =>
      BlocProvider.value(value: auth, child: MaterialApp(home: child));

  testWidgets(
      'only explicit durable real completion offers one stable check-in and logout removes it',
      (tester) async {
    final summary =
        support.measured(auth.state.session!.scope, 'original-session-id');
    await tester
        .pumpWidget(host(WorkoutResultScreen.measured(summary: summary)));
    expect(find.byType(WorkoutCheckInCard), findsNothing);
    await tester.pumpWidget(host(
        WorkoutResultScreen.measured(summary: summary, offerCheckIn: true)));
    await tester.pump();
    expect(find.byType(WorkoutCheckInCard), findsOneWidget);
    final expected = sha256.convert(utf8.encode(summary.sessionId)).toString();
    expect(
        tester
            .widget<WorkoutCheckInCard>(find.byType(WorkoutCheckInCard))
            .workoutId,
        expected);
    await tester.pumpWidget(host(
        WorkoutResultScreen.measured(summary: summary, offerCheckIn: true)));
    expect(find.byType(WorkoutCheckInCard), findsOneWidget);
    await tester.runAsync(() async {
      auth.add(const LoggedOut());
      await auth.stream.firstWhere((s) => s.status == AuthStatus.signedOut);
    });
    await tester.pump();
    expect(find.byType(WorkoutCheckInCard), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'fixture completion never offers a check-in even with completion flag',
      (tester) async {
    final real = support.measured(auth.state.session!.scope, 'fixture');
    final summary = WorkoutSessionSummary.fromJson(
        {...real.toJson(), 'provenance': 'recordedFixture'});
    await tester.pumpWidget(host(
        WorkoutResultScreen.measured(summary: summary, offerCheckIn: true)));
    expect(find.byType(WorkoutCheckInCard), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('saved detail and routine exercise results never offer another check-in', (tester) async {
    final summary = support.measured(auth.state.session!.scope, 'saved-exercise');
    await tester.pumpWidget(host(ScopedSquatResult(summary: summary, auth: auth)));
    expect(tester.widget<WorkoutResultScreen>(find.byType(WorkoutResultScreen)).offerCheckIn, false);
    await tester.pumpWidget(host(ScopedSquatResult(summary: summary, auth: auth, offerCheckIn: true, returnToRoutine: true)));
    expect(tester.widget<WorkoutResultScreen>(find.byType(WorkoutResultScreen)).offerCheckIn, false);
    await tester.pumpWidget(host(ScopedSquatResult(summary: summary, auth: auth, offerCheckIn: true)));
    expect(tester.widget<WorkoutResultScreen>(find.byType(WorkoutResultScreen)).offerCheckIn, true);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'routine summary waits for durable finish and uses attempt id across retries',
      (tester) async {
    final scope = auth.state.session!.scope;
    final store = FailingJourneyStore(scope);
    final workouts = WorkoutSessionRepository(
        scope: scope,
        store: InMemoryWorkoutSessionStore(scope: scope),
        uploadGateway: UnavailableWorkoutUploadGateway(),
        activeScope: () => scope);
    final c = RoutineJourneyController(
        scope: scope,
        activeScope: () => scope,
        routine: support.routineFixture(),
        store: store,
        workouts: workouts,
        newId: () => 'stable-attempt');
    await c.openLatest();
    await tester.pumpWidget(host(RoutineJourneyScreen(
        controller: c, onTrack: (_) async {}, onTutorial: (_) async {})));
    await tester.tap(find.byTooltip('Routine summary'));
    await tester.pump();
    expect(find.byType(WorkoutCheckInCard), findsNothing);
    store.fail = true;
    await expectLater(c.finish(), throwsStateError);
    await tester.pump();
    expect(c.checkpoint!.finished, false);
    expect(find.byType(WorkoutCheckInCard), findsNothing);
    store.fail = false;
    await c.finish();
    await tester.pump();
    expect(store.records['stable-attempt']!.finished, true);
    await tester.scrollUntilVisible(find.byType(WorkoutCheckInCard), 200);
    expect(find.byType(WorkoutCheckInCard), findsOneWidget);
    final expected = sha256.convert(utf8.encode('stable-attempt')).toString();
    expect(
        tester
            .widget<WorkoutCheckInCard>(find.byType(WorkoutCheckInCard))
            .workoutId,
        expected);
    await c.finish();
    await tester.pump();
    expect(find.byType(WorkoutCheckInCard), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    workouts.dispose();
  });
}
