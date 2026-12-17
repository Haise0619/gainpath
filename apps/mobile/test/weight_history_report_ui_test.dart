import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/analytics.dart';
import 'package:gainpath_mobile/features/analytics/presentation/member/body_metrics_screen.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  final entries = [
    MemberMeasurement(
        id: 'new',
        weightGrams: 71200,
        measuredAtMillis: DateTime.utc(2026, 12, 8, 1).millisecondsSinceEpoch,
        recordedAtMillis: DateTime.utc(2026, 12, 8, 1).millisecondsSinceEpoch,
        sourceWorkoutId: 'workout2'),
    MemberMeasurement(
        id: 'old',
        weightGrams: 72000,
        measuredAtMillis: DateTime.utc(2026, 12, 7, 1).millisecondsSinceEpoch,
        recordedAtMillis: DateTime.utc(2026, 12, 7, 1).millisecondsSinceEpoch,
        sourceWorkoutId: 'workout1'),
  ];
  testWidgets(
      'weight report retains individual workout records, delta and older-page action',
      (tester) async {
    var olderLoads = 0;
    await tester.pumpWidget(MaterialApp(
        home: BodyMetricsScreen(
            live: true,
            historyEntries: entries,
            historyMore: true,
            onLoadMore: () => olderLoads++)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('trend-period-change')), 250);
    expect(find.text('-0.8 kg · 1M'), findsOneWidget);

    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('weight-record-new')), 250);
    expect(find.text('Post-workout · self-reported'), findsWidgets);
    expect(find.text('8/12/2026 09:00 MYT'), findsOneWidget);
    await tester.ensureVisible(find.text('View all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View all'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Load older measurements'), 250);
    await tester.tap(find.text('Load older measurements'));
    expect(olderLoads, 1);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('weight history and report fit narrow width at enlarged text',
      (tester) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        builder: (c, child) => MediaQuery(
            data: MediaQuery.of(c)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!),
        home: BodyMetricsScreen(live: true, historyEntries: entries)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('weight-record-old')), 250);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('weight-record-old')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  test('legacy measurements remain readable and workout references retained',
      () {
    final legacy = {
      'id': 'old',
      'weightGrams': 72000,
      'measuredAtMillis': 1,
      'recordedAtMillis': 2
    };
    expect(MemberMeasurement.fromJson(legacy).sourceWorkoutId, isNull);
    expect(
        MemberMeasurement.fromJson({...legacy, 'sourceWorkoutId': 'workout1'})
            .sourceWorkoutId,
        'workout1');
    expect(
        () => MemberMeasurement.fromJson({...legacy, 'sourceWorkoutId': 123}),
        throwsFormatException);
  });
}
