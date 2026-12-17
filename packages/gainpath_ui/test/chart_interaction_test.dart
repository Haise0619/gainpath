import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_ui/gainpath_ui.dart';

void main() {
  testWidgets('unavailable and nonfinite bars use an explicit missing marker',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: BarChart.data([
      ChartDatum(categoryLabel: 'A', seriesLabel: 'Visits', value: null),
      ChartDatum(categoryLabel: 'B', seriesLabel: 'Visits', value: double.nan),
      ChartDatum(
          categoryLabel: 'C', seriesLabel: 'Visits', value: double.infinity),
      ChartDatum(categoryLabel: 'D', seriesLabel: 'Visits', value: 0),
    ]))));
    expect(find.text('—'), findsNWidgets(3));
  });
  testWidgets('empty and single-point charts remain inspectable after resizing',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home:
            Scaffold(body: Column(children: [TrendChart([]), BarChart([])]))));
    expect(find.text('No chart data'), findsNWidgets(2));
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 300,
                child: TrendChart.data([
                  ChartDatum(
                      categoryLabel: '4 Dec 2026',
                      seriesLabel: 'Revenue',
                      value: 12.34,
                      unit: 'MYR',
                      decimalPlaces: 2)
                ])))));
    await tester.tap(find.byType(TrendChart));
    await tester.pump();
    expect(find.text('4 Dec 2026 · Revenue: MYR 12.34'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
      'horizontal dragging selects values and missing bar remains unavailable',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 400,
                child: TrendChart([1, 2, 3],
                    labels: ['Mon', 'Tue', 'Wed'], seriesLabel: 'Sessions')))));
    await tester.dragFrom(
        tester.getTopLeft(find.byType(TrendChart)) + const Offset(10, 30),
        const Offset(370, 0));
    await tester.pump();
    expect(find.text('Wed · Sessions: 3'), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: BarChart.data([
      ChartDatum(categoryLabel: 'Wed', seriesLabel: 'Visits', value: null),
    ]))));
    await tester.tap(find.byType(BarChart));
    await tester.pumpAndSettle();
    expect(find.text('Wed · Visits: Unavailable'), findsOneWidget);
  });
  test('chart values distinguish unavailable, zero, currency and percentages',
      () {
    expect(
        const ChartDatum(
                categoryLabel: '4 Dec',
                seriesLabel: 'Receipts',
                value: 0,
                unit: 'MYR',
                decimalPlaces: 2)
            .description,
        '4 Dec · Receipts: MYR 0.00');
    expect(
        const ChartDatum(
                categoryLabel: '4 Dec',
                seriesLabel: 'Form',
                value: null,
                unit: '%')
            .description,
        '4 Dec · Form: Unavailable');
    expect(
        const ChartDatum(
                categoryLabel: '4 Dec',
                seriesLabel: 'Form',
                value: 82.5,
                unit: '%',
                decimalPlaces: 1)
            .description,
        '4 Dec · Form: 82.5%');
  });
  testWidgets(
      'trend supports hover, exit, tap and keyboard including one point',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 400,
                child: TrendChart.data([
                  ChartDatum(
                      categoryLabel: '1 Dec',
                      seriesLabel: 'Weight',
                      value: 72.5,
                      unit: 'kg',
                      decimalPlaces: 1),
                  ChartDatum(
                      categoryLabel: '4 Dec',
                      seriesLabel: 'Weight',
                      value: null,
                      unit: 'kg'),
                ])))));
    final chart = find.byType(TrendChart);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(700, 500));
    await mouse.moveTo(tester.getTopLeft(chart) + const Offset(10, 30));
    await tester.pump();
    expect(find.text('1 Dec · Weight: 72.5 kg'), findsOneWidget);
    await mouse.moveTo(const Offset(700, 500));
    await tester.pump();
    expect(find.text('1 Dec · Weight: 72.5 kg'), findsNothing);
    await tester.tapAt(tester.getTopRight(chart) + const Offset(-10, 30));
    await tester.pump();
    expect(find.text('4 Dec · Weight: Unavailable'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(find.text('1 Dec · Weight: 72.5 kg'), findsOneWidget);
    await mouse.removePointer();
    expect(tester.takeException(), isNull);
  });
  testWidgets('bar exposes full category, series and unit on tap',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 400,
                child: BarChart.data([
                  ChartDatum(
                      categoryLabel: '4 Dec 2026',
                      seriesLabel: 'Bookings',
                      value: 3,
                      unit: 'bookings')
                ])))));
    await tester.tap(find.byType(BarChart));
    await tester.pumpAndSettle();
    expect(find.text('4 Dec 2026 · Bookings: 3 bookings'), findsOneWidget);
  });
}
