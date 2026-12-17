import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_domain/gainpath_domain.dart' as domain;
import 'package:gainpath_mobile/features/coaching/application/coach_group_classes_controller.dart';
import 'package:gainpath_mobile/features/coaching/presentation/coach/roster_screen.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('Coach Schedule Timeline UI', () {
    final baseUtc = DateTime.utc(2026, 11, 30, 0, 0); // 08:00 MYT
    final nowMillis = DateTime.utc(2026, 11, 30, 0, 30).millisecondsSinceEpoch; // 08:30 MYT

    // 09:00 - 10:00 MYT (Coaching, Next Up)
    final coach1Start = baseUtc.add(const Duration(hours: 1)).millisecondsSinceEpoch;
    final coach1End = baseUtc.add(const Duration(hours: 2)).millisecondsSinceEpoch;

    // 10:00 - 11:00 MYT (Group Class)
    final gcStart = baseUtc.add(const Duration(hours: 2)).millisecondsSinceEpoch;
    final gcEnd = baseUtc.add(const Duration(hours: 3)).millisecondsSinceEpoch;

    // 11:30 - 12:30 MYT (Coaching, Cancelled - low emphasis)
    final coach2Start = baseUtc.add(const Duration(hours: 3, minutes: 30)).millisecondsSinceEpoch;
    final coach2End = baseUtc.add(const Duration(hours: 4, minutes: 30)).millisecondsSinceEpoch;

    final bookingNextUp = Booking(
      id: 'bk-1',
      coachId: 'coach-1',
      coachName: 'Coach Alex',
      memberName: 'Alice Tan',
      branch: 'Main Studio',
      start: DateTime.fromMillisecondsSinceEpoch(coach1Start),
      durationMin: 60,
      fee: 100,
      status: BookingStatus.confirmed,
    );

    final bookingCancelled = Booking(
      id: 'bk-2',
      coachId: 'coach-1',
      coachName: 'Coach Alex',
      memberName: 'Bob Lim',
      branch: 'West Studio',
      start: DateTime.fromMillisecondsSinceEpoch(coach2Start),
      durationMin: 60,
      fee: 100,
      status: BookingStatus.cancelled,
    );

    final record1 = domain.PersistedBookingRecord(
      bookingId: 'bk-1',
      organizationId: 'org-1',
      memberId: 'm-1',
      coachId: 'coach-1',
      branchId: 'main-studio',
      requestId: 'r-1',
      startAtMillis: coach1Start,
      endAtMillis: coach1End,
      durationMinutes: 60,
      status: domain.BookingStatus.confirmed,
      holdExpiresAtMillis: coach1Start - 1800000,
      localDate: '2026-11-30',
      timeZone: 'Asia/Kuala_Lumpur',
      policyVersion: 'v1',
      createdAtMillis: coach1Start - 3600000,
      startLabel: '09:00 GMT+8',
      endLabel: '10:00 GMT+8',
      expiryLabel: '08:30 GMT+8',
      memberDisplayName: 'Alice Tan',
    );

    final record2 = domain.PersistedBookingRecord(
      bookingId: 'bk-2',
      organizationId: 'org-1',
      memberId: 'm-2',
      coachId: 'coach-1',
      branchId: 'west-studio',
      requestId: 'r-2',
      startAtMillis: coach2Start,
      endAtMillis: coach2End,
      durationMinutes: 60,
      status: domain.BookingStatus.cancelled,
      holdExpiresAtMillis: coach2Start - 1800000,
      localDate: '2026-11-30',
      timeZone: 'Asia/Kuala_Lumpur',
      policyVersion: 'v1',
      createdAtMillis: coach2Start - 3600000,
      startLabel: '11:30 GMT+8',
      endLabel: '12:30 GMT+8',
      expiryLabel: '11:00 GMT+8',
      memberDisplayName: 'Bob Lim',
    );

    Future<CoachGroupClassesController> makeController() async {
      final controller = CoachGroupClassesController(
        isCurrent: () => true,
        load: () async => {
          'serverNowMillis': nowMillis,
          'classes': [
            {
              'id': 'gc-1',
              'title': 'HIIT Circuit',
              'category': 'HIIT',
              'branchName': 'Main Studio',
              'venue': 'Studio A',
              'startAtMillis': gcStart,
              'endAtMillis': gcEnd,
              'capacity': 15,
              'activeCount': 8,
              'status': 'Open',
            },
          ],
        },
      );
      await controller.refresh();
      return controller;
    }

    testWidgets(
        'interleaves Coaching & Group Classes in 24h timeline without duplicate Next Up or GMT+8',
        (t) async {
      final gcController = await makeController();
      addTearDown(gcController.dispose);

      var messageTapped = false;
      var cancelTapped = false;

      await t.pumpWidget(
        MaterialApp(
          home: CoachRosterScreen(
            persistedBookings: [bookingCancelled, bookingNextUp],
            recordFor: (id) => id == 'bk-1' ? record1 : record2,
            groupClassesController: gcController,
            todayLocalDate: '2026-11-30',
            serverNowMillis: nowMillis,
            onMessage: (_) => messageTapped = true,
            onCancel: (_) => cancelTapped = true,
            onOpenMessages: () {},
          ),
        ),
      );
      await t.pumpAndSettle();

      // Single timezone notice in date area, none on cards
      expect(find.text('Malaysia Time (MYT · UTC+8)'), findsOneWidget);
      expect(find.textContaining('GMT+8'), findsNothing);

      // 24-hour times rendered
      expect(find.text('09:00'), findsOneWidget);
      expect(find.text('10:00'), findsNWidgets(2)); // bk-1 end + gc-1 start
      expect(find.text('11:00'), findsOneWidget);
      expect(find.text('11:30'), findsOneWidget);
      expect(find.text('12:30'), findsOneWidget);

      // Type labels
      expect(find.text('Coaching'), findsNWidgets(2));
      expect(find.text('Group Class'), findsOneWidget);

      // Next Up integrated (Alice Tan appears ONCE, not duplicated!)
      expect(find.text('Alice Tan'), findsOneWidget);
      expect(find.textContaining('NEXT UP'), findsOneWidget);

      // Cancelled record still present & accessible
      expect(find.text('Bob Lim'), findsOneWidget);
      expect(find.text('Cancelled'), findsOneWidget);

      // Chronological order: Alice Tan (09:00) -> HIIT Circuit (10:00) -> Bob Lim (11:30)
      final aliceY = t.getTopLeft(find.text('Alice Tan')).dy;
      final hiitY = t.getTopLeft(find.text('HIIT Circuit')).dy;
      final bobY = t.getTopLeft(find.text('Bob Lim')).dy;
      expect(aliceY, lessThan(hiitY));
      expect(hiitY, lessThan(bobY));

      // Preserved interactions
      await t.tap(find.text('Message'));
      expect(messageTapped, isTrue);
      await t.tap(find.byTooltip('Cancel session'));
      expect(cancelTapped, isTrue);
    });

    for (final width in [320.0, 360.0, 430.0]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets(
            'renders timeline without overflow at ${width}dp and ${scale}x text scale',
            (t) async {
          t.view.physicalSize = Size(width, 800);
          t.view.devicePixelRatio = 1.0;
          addTearDown(t.view.reset);

          final gcController = await makeController();
          addTearDown(gcController.dispose);

          await t.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: CoachRosterScreen(
                  persistedBookings: [bookingNextUp, bookingCancelled],
                  recordFor: (id) => id == 'bk-1' ? record1 : record2,
                  groupClassesController: gcController,
                  todayLocalDate: '2026-11-30',
                  serverNowMillis: nowMillis,
                  onMessage: (_) {},
                  onNotes: (_) {},
                  onCancel: (_) {},
                  onOpenMessages: () {},
                ),
              ),
            ),
          );
          await t.pumpAndSettle();

          expect(t.takeException(), isNull);
          expect(find.text('Alice Tan'), findsOneWidget);
          expect(find.text('HIIT Circuit'), findsOneWidget);
        });
      }
    }
  });
}
