import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_mobile/features/coaching/application/coach_group_classes_controller.dart';

Map<String, dynamic> classRow(
        {String id = 'class-1', String status = 'Open'}) =>
    {
      'id': id,
      'title': 'Strength Lab',
      'category': 'Strength',
      'branchId': 'main',
      'branchName': 'Main Branch',
      'venue': 'Studio A',
      'startAtMillis': 1796007600000,
      'endAtMillis': 1796011200000,
      'capacity': 16,
      'activeCount': 3,
      'status': status
    };
void main() {
  test('deduplicates refresh and preserves confirmed classes while refreshing',
      () async {
    var calls = 0;
    Completer<Map<String, dynamic>>? pending;
    final c = CoachGroupClassesController(
        isCurrent: () => true,
        load: () async {
          calls++;
          return pending?.future ??
              {
                'serverNowMillis': 1796000000000,
                'classes': [classRow()]
              };
        });
    await c.refresh();
    expect(c.rows.single.title, 'Strength Lab');
    pending = Completer<Map<String, dynamic>>();
    final a = c.refresh(), b = c.refresh();
    expect(calls, 2);
    expect(c.loading, true);
    expect(c.rows.single.venue, 'Studio A');
    pending.complete({
      'serverNowMillis': 1796000000000,
      'classes': [classRow(id: 'new')]
    });
    await Future.wait([a, b]);
    expect(c.rows.single.id, 'new');
    c.dispose();
  });
  test('late results and prior rows do not survive account invalidation',
      () async {
    var current = true;
    final pending = Completer<Map<String, dynamic>>();
    final c = CoachGroupClassesController(
        isCurrent: () => current, load: () => pending.future);
    final f = c.refresh();
    current = false;
    pending.complete({
      'serverNowMillis': 1796000000000,
      'classes': [classRow()]
    });
    await f;
    expect(c.rows, isEmpty);
    c.dispose();
  });
  test('read failure is explicit and does not remove previously loaded classes',
      () async {
    var fail = false;
    final c = CoachGroupClassesController(
        isCurrent: () => true,
        load: () async {
          if (fail) throw StateError('server');
          return {
            'serverNowMillis': 1796000000000,
            'classes': [classRow()]
          };
        });
    await c.refresh();
    fail = true;
    await c.refresh();
    expect(c.error, isNotNull);
    expect(c.rows.length, 1);
    c.dispose();
  });
  test('rejects invalid class times instead of inventing schedule entries', () {
    expect(() => CoachGroupClass.fromJson({...classRow(), 'endAtMillis': 1}),
        throwsFormatException);
  });
  test('synchronous transport failure remains retryable', () async {
    var calls = 0;
    final c = CoachGroupClassesController(
        isCurrent: () => true,
        load: () {
          if (calls++ == 0) throw StateError('transport');
          return Future.value({
            'serverNowMillis': 1796000000000,
            'classes': [classRow()]
          });
        });
    await c.refresh();
    expect(c.error, isNotNull);
    await c.refresh();
    expect(calls, 2);
    expect(c.rows.length, 1);
    c.dispose();
  });
}
