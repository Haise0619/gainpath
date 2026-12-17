import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:gainpath_mobile/features/coaching/application/coach_group_classes_controller.dart';
import 'package:gainpath_mobile/features/coaching/presentation/coach/coach_group_class_details_screen.dart';
import 'package:gainpath_mobile/features/coaching/presentation/coach/coach_group_classes_section.dart';
import 'package:gainpath_mobile/features/coaching/presentation/coach/roster_screen.dart';

Map<String, dynamic> _classRow({
  String id = 'c1',
  required int startAtMillis,
  required int endAtMillis,
  String status = 'Open',
}) =>
    {
      'id': id,
      'title': 'Strength Lab',
      'category': 'Strength',
      'branchName': 'Main Studio',
      'venue': 'Room A',
      'startAtMillis': startAtMillis,
      'endAtMillis': endAtMillis,
      'capacity': 12,
      'activeCount': 2,
      'status': status,
      'description': 'Compound strength fundamentals.',
      'difficulty': 'Intermediate',
      'eligibility': 'Paid Members',
      'attendedCount': 0,
      'absentCount': 0,
      'cancellationCount': 0,
    };

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  testWidgets('read-only details never offer attendance writes', (t) async {
    final now = DateTime.utc(2026, 11, 30, 5).millisecondsSinceEpoch;
    final item = _classRow(startAtMillis: now - 7200000, endAtMillis: now - 3600000, status: 'Completed');
    await t.pumpWidget(MaterialApp(home: CoachGroupClassDetailsScreen(
      initialClass: CoachGroupClass.fromJson(item), isCurrent: () => true,
      loadDetail: (_) async => {'item': item, 'participants': [{'memberId': 'm', 'name': 'Alice', 'status': 'Registered'}], 'serverNowMillis': now, 'canMarkAttendance': false},
      markAttendance: (_, __, ___, ____) async => throw StateError('must not write'),
    )));
    await t.pumpAndSettle();
    expect(find.text('Could not load class details. Retry to update.'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'Absent'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Attended'), findsNothing);
    expect(t.takeException(), isNull);
  });


  testWidgets(
      'tapping group class card opens details, shows participants, and marks attendance when completed',
      (t) async {
    final now = DateTime.utc(2026, 11, 30, 5).millisecondsSinceEpoch;
    final start = DateTime.utc(2026, 11, 30, 1).millisecondsSinceEpoch;
    final end = DateTime.utc(2026, 11, 30, 2).millisecondsSinceEpoch;

    var refreshCount = 0;
    final calls = <({String classId, String memberId, String status})>[];

    final controller = CoachGroupClassesController(
      isCurrent: () => true,
      load: () async {
        refreshCount++;
        return {
          'serverNowMillis': now,
          'classes': [
            _classRow(startAtMillis: start, endAtMillis: end, status: 'Completed')
          ],
        };
      },
    );
    addTearDown(controller.dispose);
    await controller.refresh();
    expect(refreshCount, 1);

    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CoachGroupClassesSection(
              controller: controller,
              day: DateTime(2026, 11, 30),
              dateScope: CoachDateScope.allDates,
              history: true,
              query: '',
              statusFilter: 'All',
              nowMillis: now,
              onLoadDetail: (classId) async => {
                'serverNowMillis': now,
                'item': _classRow(
                  id: classId,
                  startAtMillis: start,
                  endAtMillis: end,
                  status: 'Completed',
                ),
                'participants': [
                  {
                    'memberId': 'm1',
                    'name': 'Alice Tan',
                    'status': 'Registered',
                  },
                  {
                    'memberId': 'm2',
                    'name': 'Bob Lim',
                    'status': 'Cancelled',
                  },
                ],
              },
              onMarkAttendance: (classId, memberId, status, requestId) async {
                expect(requestId, isNotEmpty);
                calls.add((classId: classId, memberId: memberId, status: status));
              },
            ),
          ),
        ),
      ),
    );
    await t.pump();

    await t.tap(find.text('Strength Lab'));
    await t.pumpAndSettle();

    expect(find.byType(CoachGroupClassDetailsScreen), findsOneWidget);
    expect(find.text('Compound strength fundamentals.'), findsOneWidget);
    expect(find.text('PARTICIPANTS (1)'), findsOneWidget);
    expect(find.text('Alice Tan'), findsOneWidget);
    expect(find.text('CANCELLED (1)'), findsOneWidget);
    expect(find.text('Bob Lim'), findsOneWidget);

    await t.tap(find.text('Attended').last);
    await t.pumpAndSettle();

    expect(calls, [(classId: 'c1', memberId: 'm1', status: 'Attended')]);
    expect(find.text('1 Attended'), findsOneWidget);

    await t.pageBack();
    await t.pumpAndSettle();
    expect(refreshCount, 2);
  });

  testWidgets('upcoming class hides attendance action buttons with notice',
      (t) async {
    final now = DateTime.utc(2026, 11, 30, 1).millisecondsSinceEpoch;
    final start = DateTime.utc(2026, 11, 30, 3).millisecondsSinceEpoch;
    final end = DateTime.utc(2026, 11, 30, 4).millisecondsSinceEpoch;

    final summary = CoachGroupClass.fromJson(
        _classRow(startAtMillis: start, endAtMillis: end));

    await t.pumpWidget(
      MaterialApp(
        home: CoachGroupClassDetailsScreen(
          initialClass: summary,
          nowMillis: now,
          isCurrent: () => true,
          loadDetail: (classId) async => {
            'serverNowMillis': now,
            'item': _classRow(
                id: classId, startAtMillis: start, endAtMillis: end),
            'participants': [
              {'memberId': 'm1', 'name': 'Alice Tan', 'status': 'Registered'},
            ],
          },
          markAttendance: (_, __, ___, ____) async {},
        ),
      ),
    );
    await t.pumpAndSettle();

    expect(find.text('Attendance marking opens once the class ends.'),
        findsOneWidget);
    expect(find.text('Attended'), findsNothing);
    expect(find.text('Absent'), findsNothing);
  });
}
