import 'package:flutter/material.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_admin_web/features/recommendation/application/exercise_insights.dart';
import 'package:gainpath_admin_web/features/recommendation/presentation/admin/exercise_guidance_coverage_list.dart';

void main() {
  testWidgets('coverage supports enlarged text and renders review images',
      (tester) async {
    final rows = [
      for (final count in [0, 2])
        ContentCoverage.parse({
          'exerciseId': 'sample-$count',
          'name':
              count == 0 ? 'Standing Lateral Raise' : 'Standard Floor Push-up',
          'category': 'Strength',
          'coverage': count == 0 ? 'missing_published_tutorial' : 'covered',
          'publishedTutorials': count,
          'attentionGap': null,
        })
    ];
    const key = ValueKey('coverage-render');
    if (const bool.fromEnvironment('CHART_RENDER')) {
      final loader = FontLoader('Barlow')
        ..addFont(Future.value(ByteData.sublistView(
            File('../mobile/assets/fonts/Barlow-Regular.ttf')
                .readAsBytesSync())));
      await loader.load();
    }
    for (final width in [360.0, 1100.0]) {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
          theme: ThemeData(fontFamily: 'Barlow'),
          home: MediaQuery(
              data: MediaQueryData(
                  textScaler: TextScaler.linear(width == 360 ? 2 : 1)),
              child: RepaintBoundary(
                  key: key,
                  child: Scaffold(
                      body: SingleChildScrollView(
                          child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: ExerciseGuidanceCoverageList(
                                  entries: rows))))))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (const bool.fromEnvironment('CHART_RENDER')) {
        final boundary =
            tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final file = File(
              '../../build/chart-interactions-20261204/coverage-${width.toInt()}.png');
          await file.parent.create(recursive: true);
          await file.writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
    }
  });
  final rows = [
    for (final count in [0, 2])
      ContentCoverage.parse({
        'exerciseId': 'exercise-$count',
        'name': 'Exercise $count',
        'category': 'Strength',
        'coverage': count == 0 ? 'missing_published_tutorial' : 'covered',
        'publishedTutorials': count,
        'attentionGap': null,
      })
  ];
  for (final width in [360.0, 1000.0]) {
    testWidgets('coverage preserves counts and labels at $width',
        (tester) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: ExerciseGuidanceCoverageList(entries: rows)))));
      expect(find.text('No published instruction'), findsOneWidget);
      expect(find.text('Published instruction available'), findsOneWidget);
      expect(find.text('2 published tutorial projections'), findsOneWidget);
      expect(find.text('0 published tutorial projections'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('empty and unavailable coverage have distinct messages',
      (tester) async {
    for (final unavailable in [false, true]) {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ExerciseGuidanceCoverageList(
                  entries: const [], unavailable: unavailable))));
      expect(
          find.text(unavailable
              ? 'Content coverage is unavailable. Retry loading Exercise Insights.'
              : 'No exercises match these filters.'),
          findsOneWidget);
    }
  });
}
