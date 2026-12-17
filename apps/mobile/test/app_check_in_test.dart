import 'dart:async';
import 'package:gainpath_mobile/infrastructure/firebase/firebase_app_check_in_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:gainpath_domain/gainpath_domain.dart' show SessionScope;
import 'package:gainpath_mobile/features/gamification/domain/app_check_in.dart';
import 'package:gainpath_mobile/features/gamification/application/app_check_in_cubit.dart';
import 'package:gainpath_mobile/features/gamification/presentation/member/app_check_in_dashboard.dart';

Map<String, dynamic> snapshotJson(SessionScope scope,
    {bool claimed = false, bool premium = false}) {
  final now = DateTime.utc(2026, 10, 26, 4).millisecondsSinceEpoch,
      today = DateTime.utc(2026, 10, 26);
  return {
    'schemaVersion': 1,
    'organizationId': scope.organizationId,
    'memberId': scope.userId,
    'policyVersion': 'app-check-in-v1',
    'timezone': 'Asia/Kuala_Lumpur',
    'pointsPerClaim': 50,
    'balance': claimed ? (premium ? 75 : 50) : 0,
    if (premium) 'availablePoints': claimed ? 0 : 75,
    'today': '2026-10-26',
    'claimedToday': claimed,
    'currentStreak': claimed ? 1 : 0,
    'longestStreak': claimed ? 1 : 0,
    'totalClaims': claimed ? 1 : 0,
    'serverNowMillis': now,
    'nextResetMillis': DateTime.utc(2026, 10, 26, 16).millisecondsSinceEpoch,
    'days': [
      for (var i = 0; i < 7; i++)
        {
          'date': today
              .subtract(Duration(days: 6 - i))
              .toIso8601String()
              .substring(0, 10),
          'claimed': i == 6 && claimed
        }
    ],
    'recentClaims': claimed
        ? [
            {
              'schemaVersion': 1,
              'organizationId': scope.organizationId,
              'memberId': scope.userId,
              'date': '2026-10-26',
              'points': premium ? 75 : 50,
              if (premium) ...{
                'basePoints': 50,
                'premiumBonusPoints': 25,
                'premiumBonusPolicyVersion': 'premium-25-v1',
              },
              'claimedAtMillis': now,
              'policyVersion': 'app-check-in-v1',
              'source': 'app_check_in'
            }
          ]
        : [],
    'badges': [
      for (var i = 0; i < 3; i++)
        {
          'id': ['first-check-in', 'check-in-streak-3', 'check-in-streak-7'][i],
          'title': [
            'First check-in',
            'Three-day streak',
            'Seven-day streak'
          ][i],
          'requiredStreak': [1, 3, 7][i],
          'unlockedAtMillis': i == 0 && claimed ? now : null
        }
    ]
  };
}

class FakeCheckIn implements AppCheckInRepository {
  FakeCheckIn(this.scope);
  @override
  final SessionScope scope;
  bool claimed = false, offline = false, premium = false;
  int claims = 0;
  Completer<void>? pending, overviewDelay;
  @override
  Future<AppCheckInResult> overview() async {
    if (overviewDelay != null) await overviewDelay!.future;
    if (offline) throw StateError('offline');
    return AppCheckInResult(
        AppCheckInSnapshot.fromJson(
            snapshotJson(scope, claimed: claimed, premium: premium), scope),
        awarded: false);
  }

  @override
  Future<AppCheckInResult> claim() async {
    claims++;
    if (pending != null) await pending!.future;
    if (offline) throw StateError('offline');
    final awarded = !claimed;
    claimed = true;
    return AppCheckInResult(
        AppCheckInSnapshot.fromJson(
            snapshotJson(scope, claimed: true, premium: premium), scope),
        awarded: awarded);
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  final scope = SessionScope(userId: 'member', organizationId: 'gainpath');
  test('shows the Premium offer and confirms the amount on the receipt',
      () async {
    final repo = FakeCheckIn(scope)..premium = true;
    final cubit = AppCheckInCubit(repository: repo, activeScope: () => scope);
    await cubit.refresh();
    expect(cubit.state.snapshot!.pointsPerClaim, 75);
    await cubit.claim();
    expect(cubit.state.snapshot!.balance, 75);
    expect(cubit.state.message, '+75 points · app check-in saved');
    await cubit.close();
  });
  test(
      'return refresh retains the confirmed daily claim snapshot while pending',
      () async {
    final repo = FakeCheckIn(scope)..claimed = true;
    final c = AppCheckInCubit(repository: repo, activeScope: () => scope);
    await c.refresh();
    final confirmed = c.state.snapshot;
    repo.overviewDelay = Completer<void>();
    final refresh = c.refresh();
    expect(c.state.status, AppCheckInStatus.ready);
    expect(c.state.snapshot, same(confirmed));
    expect(c.state.snapshot!.claimedToday, true);
    expect(c.state.claiming, false);
    await c.claim();
    expect(repo.claims, 0);
    repo.overviewDelay!.complete();
    await refresh;
    expect(c.state.status, AppCheckInStatus.ready);
    expect(c.state.snapshot!.claimedToday, true);
    await c.close();
  });
  test('shows the Premium offer and confirms the amount on the receipt',
      () async {
    final repo = FakeCheckIn(scope)..premium = true;
    final cubit = AppCheckInCubit(repository: repo, activeScope: () => scope);
    await cubit.refresh();
    expect(cubit.state.snapshot!.pointsPerClaim, 75);
    await cubit.claim();
    expect(cubit.state.snapshot!.balance, 75);
    expect(cubit.state.message, '+75 points · app check-in saved');
    await cubit.close();
  });

  test(
      'first claim response with a remaining offer is rejected instead of inventing success',
      () async {
    var committed = false, awards = 0;
    final repo = FirebaseAppCheckInRepository(
        scope: scope,
        activeScope: () => scope,
        invoke: (request) async {
          if (request['action'] == 'claim') committed = true;
          final data = snapshotJson(scope, claimed: committed);
          // Reproduce the server's pre-claim offer calculation after commit.
          data['availablePoints'] = 50;
          return {'awarded': request['action'] == 'claim', 'snapshot': data};
        });
    final cubit = AppCheckInCubit(
        repository: repo, activeScope: () => scope, onAwarded: () => awards++);
    await cubit.refresh();
    await cubit.claim();
    expect(committed, true);
    expect(cubit.state.status, AppCheckInStatus.error);
    expect(cubit.state.snapshot!.balance, 0);
    expect(cubit.state.snapshot!.currentStreak, 0);
    expect(awards, 0);
    await cubit.close();
  });
  test('correct first claim response confirms points streak and receipt once',
      () async {
    var committed = false, awards = 0, claimCalls = 0;
    final repo = FirebaseAppCheckInRepository(
        scope: scope,
        activeScope: () => scope,
        invoke: (request) async {
          final claiming = request['action'] == 'claim';
          final awarded = claiming && !committed;
          if (claiming) {
            claimCalls++;
            committed = true;
          }
          final data = snapshotJson(scope, claimed: committed);
          data['availablePoints'] = committed ? 0 : 50;
          return {'awarded': awarded, 'snapshot': data};
        });
    final cubit = AppCheckInCubit(
        repository: repo, activeScope: () => scope, onAwarded: () => awards++);
    await cubit.refresh();
    await cubit.claim();
    expect(cubit.state.status, AppCheckInStatus.ready);
    expect(cubit.state.snapshot!.balance, 50);
    expect(cubit.state.snapshot!.currentStreak, 1);
    expect(cubit.state.snapshot!.claimedToday, true);
    expect(cubit.state.snapshot!.recentClaims.single.points, 50);
    expect(cubit.state.message, '+50 points · app check-in saved');
    await cubit.claim();
    expect(claimCalls, 1);
    expect(awards, 1);
    await cubit.refresh();
    expect(cubit.state.snapshot!.claimedToday, true);
    expect(cubit.state.snapshot!.balance, 50);
    expect(awards, 1);
    await cubit.close();
  });
  test(
      'duplicate taps share one request and points change only after server response',
      () async {
    final repo = FakeCheckIn(scope)..pending = Completer<void>();
    final c = AppCheckInCubit(repository: repo, activeScope: () => scope);
    await c.refresh();
    final first = c.claim();
    await c.claim();
    expect(repo.claims, 1);
    expect(c.state.snapshot!.balance, 0);
    repo.pending!.complete();
    await first;
    expect(c.state.snapshot!.balance, 50);
    expect(c.state.snapshot!.claimedToday, true);
    await c.close();
  });
  test('failed claim keeps old points and retry reconciles server response',
      () async {
    final repo = FakeCheckIn(scope);
    final c = AppCheckInCubit(repository: repo, activeScope: () => scope);
    await c.refresh();
    repo.offline = true;
    await c.claim();
    expect(c.state.status, AppCheckInStatus.error);
    expect(c.state.snapshot!.balance, 0);
    repo.offline = false;
    await c.claim();
    expect(c.state.snapshot!.balance, 50);
    await c.close();
  });
  test('account switch discards in-flight claim and captured points', () async {
    SessionScope? active = scope;
    final repo = FakeCheckIn(scope)..pending = Completer<void>();
    final c = AppCheckInCubit(repository: repo, activeScope: () => active);
    await c.refresh();
    final claim = c.claim();
    active = null;
    c.invalidate();
    repo.pending!.complete();
    await claim;
    expect(c.state.status, AppCheckInStatus.inactive);
    expect(c.state.snapshot, isNull);
    await c.close();
  });
  testWidgets(
      'live rewards claims then opens real badges on a secondary small-screen route',
      (tester) async {
    tester.view.physicalSize = const Size(320, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = FakeCheckIn(scope),
        c = AppCheckInCubit(
            repository: FakeCheckIn(scope), activeScope: () => scope);
    await c.refresh();
    await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.4)),
            child: child!),
        home: StreamBuilder<AppCheckInState>(
            stream: c.stream,
            initialData: c.state,
            builder: (_, value) => AppCheckInDashboard(
                state: value.data!, onClaim: c.claim, onRefresh: c.refresh))));
    await tester.scrollUntilVisible(find.text('Claim +50'), 180);
    await tester.tap(find.text('Claim +50'));
    await tester.pumpAndSettle();
    expect(find.text('Claimed today'), findsOneWidget);
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('training-achievements-view-all')), 180);
    await tester
        .tap(find.byKey(const ValueKey('training-achievements-view-all')));
    await tester.pumpAndSettle();
    expect(find.text('First check-in'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(repo.claims, 0);
    await tester.pumpWidget(const SizedBox());
    await c.close();
  });
  test('older refresh cannot release the lock for a newer pending claim',
      () async {
    final repo = FakeCheckIn(scope);
    final actual = AppCheckInCubit(repository: repo, activeScope: () => scope);
    await actual.refresh();
    repo.overviewDelay = Completer<void>();
    repo.pending = Completer<void>();
    final older = actual.refresh(), first = actual.claim();
    repo.overviewDelay!.complete();
    await older;
    final second = actual.claim();
    final count = repo.claims;
    repo.pending!.complete();
    await first;
    await second;
    expect(count, 1);
    await actual.close();
  });
}
