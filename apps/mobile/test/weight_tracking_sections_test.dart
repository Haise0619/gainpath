import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/analytics.dart';
import 'package:gainpath_mobile/features/analytics/presentation/member/weight_tracking_sections.dart';
import 'package:syncfusion_flutter_charts/charts.dart';

final now = DateTime.utc(2026, 12, 8, 8);
MemberMeasurement measurement(int day, int grams, {int hour = 4}) =>
    MemberMeasurement(
        id: 'day-$day-$hour',
        weightGrams: grams,
        measuredAtMillis:
            DateTime.utc(2026, 12, day, hour).millisecondsSinceEpoch,
        recordedAtMillis:
            DateTime.utc(2026, 12, day, hour).millisecondsSinceEpoch,
        sourceWorkoutId: day.isEven ? 'workout-$day' : null);
Future<void> mount(WidgetTester tester, List<MemberMeasurement> rows,
    {bool dark = false,
    double scale = 1,
    bool more = false,
    Future<void> Function()? loadAll}) async {
  await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
          useMaterial3: true,
          fontFamily: 'Barlow',
          colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF6D28D9),
              brightness: dark ? Brightness.dark : Brightness.light)),
      builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!),
      home: Scaffold(
          body: SingleChildScrollView(
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: WeightTrackingSections(
                      entries: rows,
                      now: () => now,
                      historyMore: more,
                      onLoadAll: loadAll))))));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    final loader = FontLoader('Barlow')
      ..addFont(File('assets/fonts/Barlow-Regular.ttf')
          .readAsBytes()
          .then((bytes) => ByteData.sublistView(bytes)));
    await loader.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
  testWidgets('loading and failed reads never claim an empty saved history',
      (tester) async {
    for (final loading in [true, false]) {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: WeightTrackingSections(
                      entries: const [],
                      loading: loading,
                      unavailable: !loading)))));
      await tester.pump();
      expect(find.text('No weight records yet'), findsNothing);
      expect(find.text('Your weight journey starts here'), findsNothing);
      expect(
          find.text(
              loading ? 'Loading measurements' : 'Measurements unavailable'),
          findsOneWidget);
    }
  });
  testWidgets('chart retains raw epochs and explicitly formats MYT ticks once',
      (tester) async {
    final early = measurement(7, 60000, hour: 16);
    final late = measurement(7, 60200, hour: 17);
    await mount(tester, [early, late]);
    final chart =
        tester.widget<SfCartesianChart>(find.byType(SfCartesianChart));
    final axis = chart.primaryXAxis as DateTimeAxis;
    final line = chart.series.last as LineSeries<MemberMeasurement, DateTime>;
    expect(line.xValueMapper!(late, 1)!.millisecondsSinceEpoch,
        late.measuredAtMillis);
    expect(axis.minimum!.millisecondsSinceEpoch, early.measuredAtMillis);
    expect(axis.axisLabelFormatter, isNotNull);
    final label = axis.axisLabelFormatter!(AxisLabelRenderDetails(
        late.measuredAtMillis,
        'device-local label must be ignored',
        const TextStyle(),
        axis.createRenderer(),
        DateTimeIntervalType.hours,
        'HH:mm'));
    expect(label.text, '01:00');
  });
  testWidgets('empty and single record have no meaningless date chart',
      (tester) async {
    await mount(tester, []);
    expect(find.text('Your weight journey starts here'), findsOneWidget);
    expect(find.byType(SfCartesianChart), findsNothing);
    await mount(tester, [measurement(8, 60000)]);
    expect(find.text('Your starting point'), findsOneWidget);
    expect(find.byType(SfCartesianChart), findsNothing);
    expect(find.text('1980'), findsNothing);
    final current =
        tester.widget<Text>(find.byKey(const ValueKey('trend-current-weight')));
    expect(current.data, '60.0 kg');
  });
  testWidgets(
      'real date domain, chart tap details and range-specific empty state',
      (tester) async {
    await mount(tester, [measurement(1, 60200), measurement(8, 60000)]);
    final chart =
        tester.widget<SfCartesianChart>(find.byType(SfCartesianChart));
    final axis = chart.primaryXAxis as DateTimeAxis;
    expect(axis.minimum!.year, 2026);
    expect(axis.maximum!.year, 2026);
    final line = chart.series.last as LineSeries<MemberMeasurement, DateTime>;
    line.onPointTap!(ChartPointDetails(1, 0, null, 0));
    await tester.pumpAndSettle();
    expect(find.text('60.2 kg · 1/12/2026 12:00 MYT'), findsOneWidget);
    await tester.tap(find.text('7D'));
    await tester.pumpAndSettle();
    expect(find.byType(SfCartesianChart), findsNothing);
    expect(find.text('Your starting point'), findsOneWidget);
    await mount(tester, [measurement(-50, 60000)]);
    await tester.tap(find.text('7D'));
    await tester.pumpAndSettle();
    expect(find.text('No measurements in this range'), findsOneWidget);
  });
  testWidgets(
      'history shows five newest and View all reveals remaining actual records',
      (tester) async {
    final rows = [for (var i = 1; i <= 7; i++) measurement(i, 60000 + i * 100)];
    await mount(tester, rows);
    expect(find.byKey(const ValueKey('weight-record-day-7-4')), findsOneWidget);
    expect(find.byKey(const ValueKey('weight-record-day-1-4')), findsNothing);
    await tester.scrollUntilVisible(find.text('View all'), 250);
    await tester.tap(find.text('View all'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('weight-record-day-1-4')), 250);
    expect(find.byKey(const ValueKey('weight-record-day-1-4')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
      'all range requests existing pagination and identifies partial history',
      (tester) async {
    var loads = 0;
    await mount(tester, [measurement(8, 60000)], more: true, loadAll: () async {
      loads++;
    });
    expect(find.textContaining('Based on loaded records'), findsOneWidget);
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(loads, 1);
  });
  for (final dark in [false, true]) {
    testWidgets(
        'narrow large text ${dark ? 'dark' : 'light'} keeps readable neutral records',
        (tester) async {
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await mount(tester,
          [measurement(6, 60000), measurement(7, 60400), measurement(8, 60200)],
          dark: dark, scale: 2);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
          find.byKey(const ValueKey('weight-record-day-6-4')), 250);
      expect(tester.takeException(), isNull);
      final row = find.byKey(const ValueKey('weight-record-day-7-4'));
      final value = tester.widget<Text>(
          find.descendant(of: row, matching: find.text('60.4 kg')));
      final theme = Theme.of(tester.element(row));
      expect(value.style!.color, theme.colorScheme.onSurface);
    });
  }
  for (final dark in [false, true]) {
    testWidgets('render ${dark ? 'dark' : 'light'} weight cards',
        (tester) async {
      tester.view.physicalSize = const Size(430, 1380);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final capture = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
          key: capture,
          child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ThemeData(
                  useMaterial3: true,
                  fontFamily: 'Barlow',
                  colorScheme: ColorScheme.fromSeed(
                      seedColor: const Color(0xFF6D28D9),
                      brightness: dark ? Brightness.dark : Brightness.light)),
              home: Scaffold(
                  body: SingleChildScrollView(
                      child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: WeightTrackingSections(entries: [
                            measurement(4, 61200),
                            measurement(5, 60800),
                            measurement(6, 61000),
                            measurement(7, 60400),
                            measurement(8, 60200)
                          ], now: () => now)))))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        final boundary = capture.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
        final image = await boundary.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File(
            '../../build/weight-trend-ui-20261208/weight-${dark ? 'dark' : 'light'}.png');
        await file.writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    });
  }
}
