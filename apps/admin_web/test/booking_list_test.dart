import 'package:flutter/material.dart';
import 'package:gainpath_admin_web/features/coaching/presentation/admin/booking_list_view.dart';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/gainpath_domain.dart';
import 'package:gainpath_admin_web/features/coaching/application/booking_list_cubit.dart';
import 'package:gainpath_admin_web/infrastructure/firebase/firebase_booking_list_repository.dart';

Map<String, dynamic> page() => {
      'schemaVersion': 1,
      'serverNowMillis': 1791936000000,
      'timeZone': 'Asia/Kuala_Lumpur',
      'firstLocalDate': '2026-10-14',
      'throughLocalDate': '2026-11-13',
      'records': []
    };
void main() {
  testWidgets('related booking has one back control and returns to the transaction', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder:(context)=>TextButton(
      child: const Text('View related booking'),
      onPressed:()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>AdminBookingListView(
        repository:_UnusedBookingRepository(),isCurrent:()=>true,
        loadFocusedBooking:()async=>throw StateError('Fixture unavailable'),
      ))),
    )))));
    await tester.tap(find.text('View related booking'));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);
    expect(find.text('Return'), findsNothing);
    expect(find.text('Related booking'), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('View related booking'), findsOneWidget);
  });

  testWidgets('booking cards keep identifiers collapsed and return action works at narrow widths', (tester) async {
    final record = PersistedBookingRecord(
      bookingId: 'booking-fixture', organizationId: 'org', memberId: 'member',
      coachId: 'coach', branchId: 'main', requestId: 'request',
      startAtMillis: DateTime.utc(2026, 11, 29, 2).millisecondsSinceEpoch,
      endAtMillis: DateTime.utc(2026, 11, 29, 3).millisecondsSinceEpoch,
      durationMinutes: 60, status: BookingStatus.confirmed,
      holdExpiresAtMillis: 100000, createdAtMillis: 1,
      localDate: '2026-11-29', timeZone: 'Asia/Kuala_Lumpur', policyVersion: 'v1',
      startLabel: '10:00 GMT+8', endLabel: '11:00 GMT+8', expiryLabel: 'Expired hold',
      memberDisplayName: 'Fixture Member');
    var returned = false;
    for (final width in [1100.0, 390.0]) {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(MaterialApp(home: AdminBookingListView(
        key: ValueKey(width), repository: _UnusedBookingRepository(), isCurrent: () => true,
        onReturn: () => returned = true,
        loadFocusedBooking: () async => (booking: record, branchName: 'Main Branch', coachName: 'Jackson'))));
      await tester.pumpAndSettle();
      expect(find.text('Fixture Member'), findsOneWidget);
      expect(find.text('Confirmed'), findsOneWidget);
      expect(find.text('Booking ID: booking-fixture'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Booking reference'));
      await tester.tap(find.text('Booking reference'));
      await tester.pumpAndSettle();
      expect(find.text('Booking ID: booking-fixture'), findsOneWidget);
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.text('Return'), findsNothing);
      await tester.tap(find.byType(BackButton));
      expect(returned, isTrue);
      expect(tester.takeException(), isNull);
    }
    tester.view.reset();
  });

  test(
      'Admin requires selected Coach and sends scoped read without attestation dependency',
      () async {
    Map<String, dynamic>? sent;
    String? name;
    final repository = FirebaseBookingListRepository(
        scope: SessionScope(userId: 'admin', organizationId: 'org'),
        isCurrent: () => true,
        currentUid: () => 'admin',
        call: (callName, input) async {
          name = callName;
          sent = input;
          return page();
        });
    await expectLater(repository.load(), throwsA(isA<BookingException>()));
    expect(sent, isNull);
    final cubit = BookingListCubit(
        repository: repository,
        isCurrent: () => true,
        coachId: 'selected-coach');
    await cubit.refresh();
    expect(name, 'getBookingListCommand');
    expect(sent, {
      'schemaVersion': 1,
      'organizationId': 'org',
      'coachId': 'selected-coach',
      'includeSelectedPaymentMethod':true
    });
    expect(cubit.state.page, isNotNull);
    await cubit.close();
  });
  test('Admin post-SDK drift clears list state and does not expose payload',
      () async {
    var current = true;
    final pending = Completer<Map<String, dynamic>>();
    final repository = FirebaseBookingListRepository(
        scope: SessionScope(userId: 'admin', organizationId: 'org'),
        isCurrent: () => current,
        currentUid: () => 'admin',
        call: (_, __) => pending.future);
    final cubit = BookingListCubit(
        repository: repository, isCurrent: () => current, coachId: 'coach');
    final operation = cubit.refresh();
    current = false;
    pending.complete(page());
    await operation;
    expect(cubit.state.page, isNull);
    expect(cubit.state.records, isEmpty);
    expect(cubit.state.message, contains('unavailable'));
    await cubit.close();
  });
}

class _UnusedBookingRepository extends Fake implements BookingListRepository {}
