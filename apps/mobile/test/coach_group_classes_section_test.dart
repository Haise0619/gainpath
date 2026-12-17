import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:gainpath_mobile/features/coaching/application/coach_group_classes_controller.dart';
import 'package:gainpath_mobile/features/coaching/presentation/coach/coach_group_classes_section.dart';
import 'package:gainpath_mobile/features/coaching/presentation/coach/roster_screen.dart';

Map<String, dynamic> row(String id, DateTime start, {String status = 'Open'}) =>
    {
      'id': id,
      'title': 'Class $id',
      'category': 'Strength',
      'branchName': 'Main Branch',
      'venue': 'Studio A',
      'startAtMillis': start.millisecondsSinceEpoch,
      'endAtMillis': start.add(const Duration(hours: 1)).millisecondsSinceEpoch,
      'capacity': 16,
      'activeCount': 3,
      'status': status
    };
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  testWidgets('elapsed class time survives section remount', (t) async {
    final now = DateTime.utc(2026, 11, 30, 1).millisecondsSinceEpoch;
    final c = CoachGroupClassesController(isCurrent: () => true, load: () async => {
      'serverNowMillis': now,
      'classes': [{...row('ended', DateTime.utc(2026, 11, 30)), 'endAtMillis': now + 10}]
    });
    addTearDown(c.dispose);
    await c.refresh();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpWidget(MaterialApp(home: Scaffold(body: CoachGroupClassesSection(
      controller: c, day: DateTime(2026, 11, 30), dateScope: CoachDateScope.allDates,
      history: true, query: '', statusFilter: 'All', nowMillis: now))));
    expect(find.text('Class ended'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
  });
  for (final scale in [1.0, 2.0]) {
    testWidgets(
        'assigned class schedule and history stay distinct at ${scale}x',
        (t) async {
      t.view.physicalSize = const Size(320, 740);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final now = DateTime.utc(2026, 11, 30, 1).millisecondsSinceEpoch;
      final c = CoachGroupClassesController(
          isCurrent: () => true,
          load: () async => {
                'serverNowMillis': now,
                'classes': [
                  row('today', DateTime.utc(2026, 11, 30, 2)),
                  row('tomorrow', DateTime.utc(2026, 12, 1, 2)),
                  row('past', DateTime.utc(2026, 11, 29, 2)),
                  row('cancelled', DateTime.utc(2026, 12, 2, 2),
                      status: 'Cancelled')
                ]
              });
      addTearDown(c.dispose);
      await c.refresh();
      Widget screen(
              {bool history = false,
              DateTime? selectedDay,
              String query = '',
              CoachDateScope range = CoachDateScope.selectedDay}) =>
          MaterialApp(
              home: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: Scaffold(
                      body: SingleChildScrollView(
                          child: CoachGroupClassesSection(
                              controller: c,
                              day: selectedDay ?? DateTime(2026, 11, 30),
                              dateScope: range,
                              history: history,
                              query: query,
                              statusFilter: 'All',
                              nowMillis: now)))));
      await t.pumpWidget(screen());
      await t.pump();
      expect(find.text('Class today'), findsOneWidget);
      expect(find.text('Class tomorrow'), findsNothing);
      expect(find.text('Class past'), findsNothing);
      expect(find.text('3 / 16 registered'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(
          screen(range: CoachDateScope.next7Days, query: 'tomorrow'));
      await t.pump();
      expect(find.text('Class tomorrow'), findsOneWidget);
      expect(find.text('Class today'), findsNothing);
      await t.pumpWidget(screen(history: true));
      await t.pump();
      expect(find.text('Class past'), findsOneWidget);
      expect(find.text('Class cancelled'), findsOneWidget);
      expect(find.text('Class today'), findsNothing);
      expect(t.takeException(), isNull);
      await t.pumpWidget(screen(selectedDay: DateTime(2026, 12, 10)));
      await t.pump();
      expect(find.text('Group classes'), findsNothing);
      await t.pumpWidget(screen(query: 'no matching class'));
      await t.pump();
      expect(find.text('Group classes'), findsNothing);
      expect(find.byType(IconButton), findsNothing);
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets('unavailable class read is an error instead of a zero count',
      (t) async {
    final c = CoachGroupClassesController(
        isCurrent: () => true, load: () async => throw StateError('offline'));
    addTearDown(c.dispose);
    await c.refresh();
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: CoachGroupClassesSection(
                controller: c,
                day: DateTime(2026, 11, 30),
                dateScope: CoachDateScope.allDates,
                history: false,
                query: '',
                statusFilter: 'All',
                nowMillis: 1))));
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('0'), findsNothing);
    expect(find.text('No assigned group classes for this view.'), findsNothing);
  });
}
