import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:gainpath_admin_web/features/recommendation/application/exercise_insights.dart';
import 'package:gainpath_admin_web/features/recommendation/application/exercise_insights_repository.dart';
import 'package:gainpath_admin_web/features/recommendation/presentation/admin/exercise_insights_panel.dart';
import 'support/exercise_insights_fixture.dart';

class FixtureInsightsRepository implements ExerciseInsightsRepository {
  bool current = true;
  int revision = 0, loads = 0, saves = 0;
  ExerciseInsightsQuery? lastQuery;
  Completer<Object?>? pending;
  @override
  String get organizationId => 'gainpath';
  @override
  bool get isCurrent => current;
  @override
  bool get enabled => true;
  @override
  bool get fixtureOnly => true;
  @override
  Future<Object?> load(ExerciseInsightsQuery query) async {
    loads++;
    lastQuery = query;
    return pending?.future ?? response(query);
  }

  Map<String, Object?> response(ExerciseInsightsQuery query) =>
      insightsFixture()
        ..['startAtMillis'] = query.start.millisecondsSinceEpoch
        ..['endAtMillis'] = query.end.millisecondsSinceEpoch
        ..['configurationRevision'] = revision;
  @override
  Future<InsightsConfigurationOptions> configuration() async =>
      InsightsConfigurationOptions(
          revision: revision,
          selectedPolicyIds: const [],
          availablePolicies: const [
            ReviewedPolicyChoice(
                policyId: 'fixture-policy',
                title: 'Synthetic squat policy',
                definition:
                    'Exact squat group · fixture-only reviewed policy; not eligibility')
          ]);
  @override
  Future<int> saveConfiguration(
      int expectedRevision, List<String> policyIds) async {
    if (!current ||
        expectedRevision != revision ||
        policyIds.single != 'fixture-policy') {
      throw const ExerciseInsightsUnavailable();
    }
    saves++;
    return ++revision;
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  Future<void> show(WidgetTester tester,
      {ExerciseInsightsRepository? repo,
      void Function(String, List<List<Object?>>)? export,
      VoidCallback? onOpenCatalog,
      Size size = const Size(1400, 1100),
      double scale = 1}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!),
        home: Scaffold(
            body: ExerciseInsightsPanel(
                repository: repo,
                clock: () => insightsNow,
                onExport: export,
                onOpenCatalog: onOpenCatalog))));
    await tester.pumpAndSettle();
  }

  testWidgets('unavailable coverage uses placeholders rather than zero counts',
      (tester) async {
    await show(tester);
    expect(find.text('Exercise Guidance Coverage'), findsOneWidget);
    expect(
        find.text(
            'Catalog coverage is unavailable for this session. No counts are shown.'),
        findsOneWidget);
    expect(find.text('—'), findsNWidgets(4));
    expect(find.text('Production processing is not activated.'), findsNothing);
    expect(find.text('Exercises Needing Attention'), findsNothing);
    expect(find.text('Threshold configuration'), findsNothing);
  });
  testWidgets(
      'coverage KPIs describe current catalog while performance remains separate',
      (tester) async {
    final repo = FixtureInsightsRepository();
    await show(tester, repo: repo);
    expect(find.text('Total Catalog Exercises'), findsOneWidget);
    expect(find.text('Exercises with Published Tutorials'), findsOneWidget);
    expect(find.text('Exercises Missing Published Tutorials'), findsOneWidget);
    expect(find.text('50.0%'), findsOneWidget);
    expect(find.text('Squat'), findsOneWidget);
    expect(find.text('Wall push-up'), findsOneWidget);
    expect(find.text('65.0%'), findsNothing);
    expect(find.text('Not Configured'), findsOneWidget);
    expect(find.text('7 days'), findsNothing);
    expect(find.text('Custom dates'), findsNothing);
    expect(repo.saves, 0);
    expect(
        find.textContaining(
            'Media playback and link reachability are not verified'),
        findsOneWidget);
  });
  testWidgets(
      'search and category filters apply to table and export without altering KPI totals',
      (tester) async {
    List<List<Object?>>? exported;
    await show(tester,
        repo: FixtureInsightsRepository(),
        export: (_, rows) => exported = rows);
    await tester.enterText(
        find.byKey(const ValueKey('coverage-search')), 'wall');
    await tester.pumpAndSettle();
    expect(find.text('Squat'), findsNothing);
    expect(find.text('Wall push-up'), findsOneWidget);
    expect(find.text('50.0%'), findsOneWidget);
    await tester
        .ensureVisible(find.byKey(const ValueKey('export-content-coverage')));
    await tester.tap(find.byKey(const ValueKey('export-content-coverage')));
    await tester.pump();
    expect(exported!.expand((r) => r), contains('Wall push-up'));
    expect(exported!.expand((r) => r), isNot(contains('Squat')));
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Upper Body').last);
    await tester.pumpAndSettle();
    expect(find.text('Wall push-up'), findsOneWidget);
    expect(find.text('Squat'), findsNothing);
  });
  testWidgets('missing tutorial filter and catalog action work',
      (tester) async {
    var opened = false;
    await show(tester,
        repo: FixtureInsightsRepository(), onOpenCatalog: () => opened = true);
    await tester.tap(find.byType(DropdownButtonFormField<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Missing').last);
    await tester.pumpAndSettle();
    expect(find.text('Wall push-up'), findsOneWidget);
    expect(find.text('Squat'), findsNothing);
    final action = find.text('Open catalog');
    await tester.ensureVisible(action);
    await tester.tap(action);
    expect(opened, true);
  });
  testWidgets(
      'withheld performance is Not Configured and never rendered as zero',
      (tester) async {
    await show(tester, repo: _WithheldRepository());
    expect(find.text('Not Configured'), findsOneWidget);
    await tester.ensureVisible(find.text('Form-score analytics'));
    await tester.tap(find.text('Form-score analytics'));
    await tester.pumpAndSettle();
    expect(
        find.textContaining(
            'Member form scores, tracking coverage and observed counts are withheld'),
        findsOneWidget);
    expect(find.text('0 disclosed groups'), findsNothing);
    expect(find.text('65.0%'), findsNothing);
  });
  testWidgets('stale account response discards all coverage', (tester) async {
    final repo = FixtureInsightsRepository()..pending = Completer<Object?>();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ExerciseInsightsPanel(
                repository: repo, clock: () => insightsNow))));
    await tester.pump();
    repo.current = false;
    repo.pending!.complete(repo.response(repo.lastQuery!));
    await tester.pumpAndSettle();
    expect(
        find.text(
            'Your Admin session changed. Reopen Exercise Guidance Coverage.'),
        findsOneWidget);
    expect(find.text('Squat'), findsNothing);
    expect(find.text('—'), findsNWidgets(4));
  });
  testWidgets('failed load has retry and retains no fabricated counts',
      (tester) async {
    final repo = _FailingRepository();
    await show(tester, repo: repo);
    expect(find.text('Coverage could not be loaded. Refresh to retry.'),
        findsOneWidget);
    expect(find.text('—'), findsNWidgets(4));
    repo.fail = false;
    await tester.tap(find.text('Refresh'));
    await tester.pumpAndSettle();
    expect(find.text('50.0%'), findsOneWidget);
  });
  testWidgets(
      'empty catalog has zero exercises and undefined coverage percentage',
      (tester) async {
    await show(tester, repo: _EmptyRepository());
    expect(find.text('0'), findsNWidgets(3));
    expect(find.text('—'), findsOneWidget);
    expect(find.text('0.0%'), findsNothing);
    expect(find.text('No active catalog exercises found.'), findsOneWidget);
  });
  testWidgets('small screen and large text keep coverage usable',
      (tester) async {
    await show(tester,
        repo: FixtureInsightsRepository(),
        size: const Size(390, 1000),
        scale: 1.5);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Form-score analytics'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

class _WithheldRepository extends FixtureInsightsRepository {
  @override
  Map<String, Object?> response(ExerciseInsightsQuery query) =>
      super.response(query)
        ..['privacy'] = {'state': 'review_required', 'policyId': null}
        ..['groups'] = [];
}

class _EmptyRepository extends _WithheldRepository {
  @override
  Map<String, Object?> response(ExerciseInsightsQuery query) =>
      super.response(query)..['content'] = [];
}

class _FailingRepository extends FixtureInsightsRepository {
  bool fail = true;
  @override
  Future<Object?> load(ExerciseInsightsQuery query) async {
    if (fail) throw StateError('offline');
    return super.load(query);
  }
}
