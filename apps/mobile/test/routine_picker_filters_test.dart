import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_mobile/features/workout/application/published_routine_catalog_cubit.dart';
import 'package:gainpath_mobile/features/workout/domain/published_routine_view.dart';
import 'package:gainpath_mobile/features/workout/presentation/member/published_routine_catalog_controls.dart';
import 'package:gainpath_mobile/features/workout/presentation/member/widgets/workout_exercise_image.dart';

PublishedRoutine routine(String id, String title, String level, int minutes,
        {String? cover}) =>
    PublishedRoutine(
        id: id,
        sourceBlueprintId: id,
        title: title,
        difficulty: level,
        estimatedMinutes: minutes,
        coverImageUrl: cover,
        exercises: const [
          PublishedRoutineExercise(
              exerciseId: 'squat',
              dayNumber: 1,
              name: 'Squat',
              category: 'Strength',
              sets: 2,
              reps: 5,
              cue: '',
              imageUrl: 'https://example.test/exercise.jpg',
              muscleGroup: 'Legs')
        ]);
void main() {
  testWidgets(
      'routine picker uses routine covers and combines search, level and duration filters',
      (tester) async {
    tester.view.physicalSize = const Size(390, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final items = [
      routine('short', 'Quick strength', 'Beginner', 15,
          cover: 'https://example.test/routine-cover.jpg'),
      routine('yoga', 'Yoga flow', 'Intermediate', 30),
      routine('long', 'Long strength', 'Advanced', 50)
    ];
    String? selected;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: PublishedRoutineCatalogControls(
                state: PublishedRoutineCatalogState(
                    status: CatalogStatus.ready, items: items),
                onRefresh: () async {},
                onLoadMore: () async {},
                onSelect: (id) => selected = id))));
    await tester.tap(find.text('Browse workouts'));
    await tester.pumpAndSettle();
    final images = tester
        .widgetList<WorkoutExerciseImage>(find.byType(WorkoutExerciseImage));
    expect(
        images.any(
            (image) => image.url == 'https://example.test/routine-cover.jpg'),
        isTrue);
    expect(images.any((image) => image.url.contains('exercise.jpg')), isFalse);
    expect(images.any((image) => image.url.isEmpty), isTrue);
    await tester.enterText(
        find.byKey(const ValueKey('workout-search')), 'yOgA');
    await tester.pumpAndSettle();
    expect(find.text('Yoga flow'), findsOneWidget);
    expect(find.text('Quick strength'), findsNothing);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Beginner').last);
    await tester.pumpAndSettle();
    expect(
        find.text('No workouts match. Try another name or clear the filters.'),
        findsOneWidget);
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Up to 20 min').last);
    await tester.pumpAndSettle();
    expect(find.text('Quick strength'), findsOneWidget);
    expect(find.text('Yoga flow'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Quick strength'));
    await tester.pumpAndSettle();
    expect(selected, 'short');
    expect(find.text('Choose a workout'), findsNothing);
  });
}
