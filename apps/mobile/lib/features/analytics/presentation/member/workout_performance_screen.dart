import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_charts/charts.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gainpath_domain/analytics.dart';
import 'widgets/local_progress_widgets.dart';
import '../../domain/member_workout_report.dart';
import '../../../workout/domain/routine_attempt.dart';
import 'widgets/contextual_progress_filter.dart';
import 'widgets/workout_measurement_scope.dart';
import '../../domain/local_member_progress_repository.dart';
import '../../../../presentation/shared/workout_fact.dart';

/// AD-M5.2 (Workout performance) — weekly lifted volume as a column
/// chart, paired with a doughnut breakdown of muscle-group split. Column
/// and doughnut are the two chart shapes that best carry this report's
/// two questions: "how much, over time" and "what proportion, right now."
class WorkoutPerformanceScreen extends StatelessWidget {
  const WorkoutPerformanceScreen(
      {super.key,
      this.localProgress,
      this.onOpenReport,
      this.onOpenWorkout,
      this.routineProgress,
      this.onOpenFilteredReport});

  final MemberLocalProgress? localProgress;
  final RoutineProgress? routineProgress;
  final VoidCallback? onOpenReport;
  final void Function(WorkoutReportFilter)? onOpenFilteredReport;
  final void Function(LocalWorkoutProgressRecord)? onOpenWorkout;

  static const _weekLabels = ['W1', 'W2', 'W3', 'W4', 'W5', 'W6', 'W7'];
  static const _sliceColors = [
    AppColors.primary,
    AppColors.primarySoft,
    AppColors.accent,
    AppColors.info,
  ];

  @override
  Widget build(BuildContext context) {
    final local = localProgress;
    if (local != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Activity trends'), actions: const []),
        body: PageBody(children: [
          const Text('Your saved workouts · AI, Video Timed and Manual'),
          const WorkoutMeasurementScope(),
          const SizedBox(height: 12),
          const ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('About measurements'),
              children: [
                Text(
                    'Weight and muscle-group volume are not recorded by these captures. No lifted kilograms or muscle split is inferred.')
              ]),
          const SizedBox(height: 16),
          ContextualProgressFilter(
              exerciseChoices: {
                for (final a in routineProgress?.records ?? <RoutineAttempt>[])
                  for (final e in a.entries)
                    a.routine.exercises[e.index].exerciseId:
                        reportExerciseNames(
                                    routineProgress?.records ?? const [])[
                                a.routine.exercises[e.index].exerciseId] ??
                            reportExerciseLabel(
                                a.routine.exercises[e.index].exerciseId),
              },
              onExport: onOpenFilteredReport ??
                  (onOpenReport == null ? null : (_) => onOpenReport!()),
              progress: local,
              reportBuilder: (filtered, filter) {
                final report = MemberWorkoutReport.build(
                    scope: local.scope,
                    source: LocalMemberProgressSnapshot(
                        records: local.records,
                        attempts: routineProgress?.records ?? const [],
                        routineHistoryAvailable: routineProgress != null),
                    filter: filter,
                    asOf: local.asOf);
                return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        WorkoutFact(
                            report.completedRoutineDays?.toString() ?? '—',
                            'Completed workouts'),
                        WorkoutFact('${report.sessions.length}', 'AI results'),
                        if (report.routines.any((r) => r.guidedMicros > 0))
                          WorkoutFact(
                              reportDuration(report.routines
                                  .fold<int>(0, (n, r) => n + r.guidedMicros)),
                              'Video active time'),
                        if ((report.manualSets ?? 0) > 0)
                          WorkoutFact(
                              '${report.manualSets}', 'Self-reported sets'),
                      ]),
                      const SizedBox(height: 12),
                      const Text(
                          'Video and manual totals describe matching workout records. AI charts use capture end dates.'),
                      ..._localDetails(context, filtered),
                    ]);
              }),
        ]),
      );
    }

    final volume = local == null
        ? context.read<AnalyticsRepository>().volumeTrend
        : <int>[];
    final data = List.generate(
        volume.length, (i) => _WeekPoint(_weekLabels[i], volume[i]));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Workout performance'),
        actions: [
          IconButton(
            icon: const Icon(Icons.ios_share_rounded),
            tooltip: 'Export',
            onPressed: () => showUnavailable(context),
          ),
        ],
      ),
      body: PageBody(
        children: [
          Row(
            children: [
              Expanded(
                  child: StatTile(
                      local == null ? '3,400' : '-', 'kg lifted this week')),
              SizedBox(width: 10),
              Expanded(
                  child: StatTile(local == null ? '+13%' : '-', 'vs last week',
                      valueColor: AppColors.success)),
            ],
          ),
          const SizedBox(height: 20),
          const Eyebrow('Weekly volume (kg)'),
          if (local != null) const Text('-'),
          Panel(
            child: SizedBox(
              height: 220,
              child: SfCartesianChart(
                plotAreaBorderWidth: 0,
                primaryXAxis: const CategoryAxis(
                  majorGridLines: MajorGridLines(width: 0),
                  axisLine: AxisLine(width: 0),
                ),
                primaryYAxis: const NumericAxis(
                  majorGridLines:
                      MajorGridLines(width: 0.6, color: AppColors.hairline),
                  axisLine: AxisLine(width: 0),
                  labelStyle: TextStyle(fontSize: 10, color: AppColors.inkSoft),
                ),
                tooltipBehavior: TooltipBehavior(enable: true),
                series: <CartesianSeries<_WeekPoint, String>>[
                  ColumnSeries<_WeekPoint, String>(
                    dataSource: data,
                    xValueMapper: (d, _) => d.label,
                    yValueMapper: (d, _) => d.value,
                    color: AppColors.primary,
                    width: 0.55,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Eyebrow('Muscle group split'),
          if (local != null) const Text('-'),
          Panel(
            child: SizedBox(
              height: 220,
              child: SfCircularChart(
                tooltipBehavior: TooltipBehavior(
                    enable: true,
                    builder: (data, point, series, pointIndex, seriesIndex) =>
                        Padding(
                            padding: const EdgeInsets.all(8),
                            child: Text(
                                '${data.label}: ${(data.ratio * 100).toStringAsFixed(1)}%',
                                style: const TextStyle(color: Colors.white)))),
                legend: const Legend(
                  isVisible: true,
                  position: LegendPosition.right,
                  textStyle: TextStyle(fontSize: 12),
                ),
                series: <CircularSeries<MuscleGroupShare, String>>[
                  DoughnutSeries<MuscleGroupShare, String>(
                    dataSource: local == null
                        ? context.read<AnalyticsRepository>().muscleGroupSplit
                        : <MuscleGroupShare>[],
                    xValueMapper: (d, _) => d.label,
                    yValueMapper: (d, _) => d.ratio,
                    dataLabelMapper: (d, _) => '${(d.ratio * 100).round()}%',
                    innerRadius: '68%',
                    cornerStyle: CornerStyle.bothCurve,
                    dataLabelSettings: const DataLabelSettings(
                      isVisible: true,
                      labelPosition: ChartDataLabelPosition.outside,
                      textStyle:
                          TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                    pointColorMapper: (d, i) =>
                        _sliceColors[i % _sliceColors.length],
                  ),
                ],
              ),
            ),
          ),
          if (local != null) ..._localDetails(context, local),
        ],
      ),
    );
  }

  List<Widget> _localDetails(
          BuildContext context, MemberLocalProgress progress) =>
      [
        LocalProgressPeriod(progress: progress),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: StatTile(
                  '${progress.weeklySessions}', 'Saved sessions this week',
                  compact: true)),
          const SizedBox(width: 10),
          Expanded(
              child: StatTile(
                  '${progress.weeklyRepetitions}', 'Full reps this week',
                  compact: true)),
        ]),
        const SizedBox(height: 10),
        Text(
            '${progress.weeklyPartialRepetitions} partial attempts this week · '
            'measurement coverage: ${localProgressCoverage(progress.weeklyCoverage)}',
            style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: 20),
        const Eyebrow('Saved sessions per week'),
        LocalWeeklyChart(progress: progress),
        const SizedBox(height: 20),
        const Eyebrow('Full reps per week'),
        LocalWeeklyChart(progress: progress, repetitions: true),
        const SizedBox(height: 12),
        const Text('Counts include saved camera captures with zero reps. '
            'Partial attempts remain separate from full reps.'),
        if (progress.records.isEmpty) ...[
          const SizedBox(height: 12),
          const Panel(child: Text('No saved camera sessions yet.')),
        ],
      ];
}

class _WeekPoint {
  final String label;
  final int value;
  const _WeekPoint(this.label, this.value);
}
