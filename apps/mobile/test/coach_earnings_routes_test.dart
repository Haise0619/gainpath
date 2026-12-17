import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_domain/gainpath_domain.dart' show BookingCursor;
import 'package:gainpath_mobile/features/analytics/presentation/coach/coach_earnings_routes.dart';

void main() {
  testWidgets('client history retries the same page with the active filters',
      (tester) async {
    final repository = _Repository();
    final cursor = BookingCursor(startAtMillis: 1795651200000, bookingId: 'a');
    repository.history = (requestedCursor) async {
      if (requestedCursor == null) {
        return CoachEarningsPage(
          records: [_session('a', 'Alice Tan')],
          nextCursor: cursor,
          todayLocalDate: '2026-11-26',
        );
      }
      if (repository.calls.length == 2) throw StateError('offline');
      return CoachEarningsPage(
        records: [_session('b', 'Next session')],
        nextCursor: null,
        todayLocalDate: '2026-11-26',
      );
    };
    await tester.pumpWidget(MaterialApp(
      home: CoachEarningsHistoryScreen(
        repository: repository,
        isCurrent: () => true,
        firstDate: '2026-11-01',
        throughDate: '2026-11-26',
        memberId: 'member-1',
        memberName: 'Alice Tan',
        onOpenSession: (_) {},
      ),
    ));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Load more'));
    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    expect(find.text('Alice Tan'), findsWidgets);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Next session'), findsOneWidget);
    expect(repository.calls, [
      ('2026-11-01', '2026-11-26', 'member-1', null, true, null),
      ('2026-11-01', '2026-11-26', 'member-1', null, true, 'a'),
      ('2026-11-01', '2026-11-26', 'member-1', null, true, 'a'),
    ]);
  });

  testWidgets('an old coach scope cannot receive history results',
      (tester) async {
    final result = Completer<CoachEarningsPage>();
    final repository = _Repository()..history = (_) => result.future;
    var current = true;
    await tester.pumpWidget(MaterialApp(
      home: CoachEarningsHistoryScreen(
        repository: repository,
        isCurrent: () => current,
        onOpenSession: (_) {},
      ),
    ));

    current = false;
    result.complete(CoachEarningsPage(
      records: [_session('a', 'Private Member')],
      nextCursor: null,
      todayLocalDate: '2026-11-26',
    ));
    await tester.pump();
    expect(find.text('Private Member'), findsNothing);
  });

  testWidgets('top filter renders polished range chips and updates filters',
      (tester) async {
    final repository = _Repository();
    repository.history = (_) async => const CoachEarningsPage(
          records: [],
          nextCursor: null,
          todayLocalDate: '2026-11-28',
        );

    await tester.pumpWidget(MaterialApp(
      home: CoachEarningsHistoryScreen(
        repository: repository,
        isCurrent: () => true,
        todayLocalDate: '2026-11-28',
        onOpenSession: (_) {},
      ),
    ));
    await tester.pumpAndSettle();

    // Verify all 4 range chips are present
    expect(find.text('This Week'), findsOneWidget);
    expect(find.text('This Month'), findsOneWidget);
    expect(find.text('All Time'), findsOneWidget);
    expect(find.text('Custom'), findsOneWidget);

    // Initial state is All Time
    expect(repository.calls.last.$1, isNull);
    expect(repository.calls.last.$2, isNull);

    // Switch to This Week
    await tester.tap(find.text('This Week'));
    await tester.pumpAndSettle();
    expect(repository.calls.last.$1, '2026-11-23');
    expect(repository.calls.last.$2, '2026-11-28');

    // Switch to This Month
    await tester.tap(find.text('This Month'));
    await tester.pumpAndSettle();
    expect(repository.calls.last.$1, '2026-11-01');
    expect(repository.calls.last.$2, '2026-11-28');
  });

  testWidgets('custom range displays interactive badge with calendar icon',
      (tester) async {
    final repository = _Repository();
    repository.history = (_) async => const CoachEarningsPage(
          records: [],
          nextCursor: null,
          todayLocalDate: '2026-11-28',
        );

    await tester.pumpWidget(MaterialApp(
      home: CoachEarningsHistoryScreen(
        repository: repository,
        isCurrent: () => true,
        firstDate: '2026-11-10',
        throughDate: '2026-11-20',
        todayLocalDate: '2026-11-28',
        onOpenSession: (_) {},
      ),
    ));
    await tester.pumpAndSettle();

    // Since firstDate and throughDate are provided, range is Custom
    expect(find.byIcon(Icons.date_range_rounded), findsOneWidget);
    expect(find.byIcon(Icons.edit_calendar_rounded), findsOneWidget);
    expect(find.text('10 Nov 2026 – 20 Nov 2026'), findsOneWidget);
  });

  testWidgets('status filter and sort operate cleanly and show reset button',
      (tester) async {
    final repository = _Repository();
    repository.history = (_) async => const CoachEarningsPage(
          records: [],
          nextCursor: null,
          todayLocalDate: '2026-11-28',
        );

    await tester.pumpWidget(MaterialApp(
      home: CoachEarningsHistoryScreen(
        repository: repository,
        isCurrent: () => true,
        todayLocalDate: '2026-11-28',
        onOpenSession: (_) {},
      ),
    ));
    await tester.pumpAndSettle();

    // Initial status and sort labels
    expect(find.text('All statuses'), findsOneWidget);
    expect(find.text('Newest first'), findsOneWidget);
    expect(find.text('Reset'), findsNothing);

    // Open status dropdown and select Confirmed
    await tester.tap(find.text('All statuses'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmed earnings').last);
    await tester.pumpAndSettle();

    // Verify Confirmed earnings is displayed, Reset button appears, and repository was called with state
    expect(find.text('Confirmed earnings'), findsOneWidget);
    expect(find.text('Reset'), findsOneWidget);
    expect(repository.calls.last.$4, CoachEarningState.confirmed);

    // Tap Reset
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(find.text('All statuses'), findsOneWidget);
    expect(find.text('Reset'), findsNothing);
    expect(repository.calls.last.$4, isNull);

    // Open sort dropdown and select Oldest first
    await tester.tap(find.text('Newest first'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oldest first').last);
    await tester.pumpAndSettle();
    expect(find.text('Oldest first'), findsOneWidget);
    expect(repository.calls.last.$5, isFalse);
  });

  testWidgets('top filter renders without overflow at 320px width and 2.0x scale',
      (tester) async {
    final repository = _Repository();
    repository.history = (_) async => const CoachEarningsPage(
          records: [],
          nextCursor: null,
          todayLocalDate: '2026-11-28',
        );

    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(
          size: Size(320, 600),
          textScaler: TextScaler.linear(2.0),
        ),
        child: CoachEarningsHistoryScreen(
          repository: repository,
          isCurrent: () => true,
          firstDate: '2026-11-10',
          throughDate: '2026-11-20',
          todayLocalDate: '2026-11-28',
          onOpenSession: (_) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('This Week'), findsOneWidget);
  });
}

CoachReportSession _session(String id, String name) => CoachReportSession(
      booking: Booking(
        id: id,
        coachId: 'coach',
        coachName: 'Coach',
        memberName: name,
        start: DateTime.utc(2026, 11, 26, 2),
        branch: 'branch',
        status: BookingStatus.completed,
        fee: 50,
      ),
      grossMinor: 5000,
      coachMinor: 3500,
      platformMinor: 1500,
      reversedMinor: 0,
      eligible: true,
    );

class _Repository implements CoachEarningsRepository {
  final calls =
      <(String?, String?, String?, CoachEarningState?, bool, String?)>[];
  late Future<CoachEarningsPage> Function(BookingCursor?) history;

  @override
  Future<CoachEarningsPage> loadEarningsHistory({
    String? firstDate,
    String? throughDate,
    CoachEarningState? state,
    String? memberId,
    BookingCursor? cursor,
    bool newestFirst = true,
  }) {
    calls.add((
      firstDate,
      throughDate,
      memberId,
      state,
      newestFirst,
      cursor?.bookingId
    ));
    return history(cursor);
  }

  @override
  Future<CoachEarningDetail> loadEarningDetail(String bookingId) =>
      throw UnimplementedError();

  @override
  Future<CoachReviewReport> loadCoachReviews() => throw UnimplementedError();
}
