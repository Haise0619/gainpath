import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_charts/charts.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gainpath_domain/analytics.dart';
import 'package:gainpath_domain/workout.dart';
import 'widgets/local_progress_widgets.dart';
import '../../domain/member_workout_report.dart';
import '../../../workout/domain/routine_attempt.dart';
import 'widgets/contextual_progress_filter.dart';
import 'widgets/workout_measurement_scope.dart';

/// AD-M5.2 (Activity timeline) — a weekly session-frequency column chart
/// up top (this report's own characteristic: density over time, not
/// trend or proportion), then the full chronological log below.
class ActivityTimelineScreen extends StatelessWidget {
  const ActivityTimelineScreen(
      {super.key,
      this.localProgress,
      this.routineProgress,
      this.onRefresh,
      this.onOpenWorkout,
      this.onOpenReport,
      this.historyOnly = false,
      this.saveStatusBuilder,
      this.onOpenFilteredReport});

  final MemberLocalProgress? localProgress;
  final bool historyOnly;
  final Widget Function(LocalWorkoutProgressRecord)? saveStatusBuilder;
  final RoutineProgress? routineProgress;
  final VoidCallback? onOpenReport;
  final void Function(WorkoutReportFilter)? onOpenFilteredReport;
  final Future<void> Function()? onRefresh;
  final void Function(LocalWorkoutProgressRecord)? onOpenWorkout;

  @override
  Widget build(BuildContext context) {
    final local = localProgress;
    if (local != null) {
      return Scaffold(
        appBar: historyOnly
            ? null
            : AppBar(title: const Text('Activity timeline'), actions: [
                if (onRefresh != null)
                  IconButton(
                      tooltip: 'Refresh',
                      onPressed: onRefresh,
                      icon: const Icon(Icons.refresh_rounded)),
              ]),
        body: localProgressRefresh(
            onRefresh: onRefresh,
            child: PageBody(children: [
              ContextualProgressFilter(
                  compact: historyOnly,
                  showDisabledExport: true,
                  onExport: onOpenFilteredReport ??
                      (onOpenReport == null ? null : (_) => onOpenReport!()),
                  progress: local,
                  builder: (filtered) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!historyOnly) ...[
                              const Eyebrow('Sessions per week'),
                              const WorkoutMeasurementScope(),
                              LocalProgressPeriod(progress: filtered),
                              LocalWeeklyChart(progress: filtered),
                              const SizedBox(height: 20),
                              const Eyebrow('Saved exercise results'),
                              Text(
                                  '${filtered.allTimeSessions} saved sessions · ${filtered.allTimeRepetitions} full reps · ${filtered.allTimePartialRepetitions} partial attempts'),
                            ],
                            if (local.records.isEmpty)
                              const Panel(
                                  child: Text('No saved camera sessions yet.'))
                            else if (filtered.records.isEmpty)
                              const Panel(
                                  child:
                                      Text('No captures match these filters.')),
                            ...filtered.records.map((record) =>
                                LocalProgressRecordTile(
                                    record: record,
                                    historyMode: historyOnly,
                                    saveStatus: saveStatusBuilder?.call(record),
                                    exerciseName: reportExerciseNames(
                                        routineProgress?.records ??
                                            const [])[record.exerciseId],
                                    utcOffset: filtered.utcOffset,
                                    onOpenWorkout: onOpenWorkout)),
                          ])),
            ])),
      );
    }
    final counts = local == null
        ? context.read<AnalyticsRepository>().sessionsPerWeek
        : <int>[];
    final labels = local == null
        ? context.read<AnalyticsRepository>().sessionWeekLabels
        : <String>[];
    final data =
        List.generate(counts.length, (i) => _WeekCount(labels[i], counts[i]));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Activity timeline'),
        actions: [
          if (local != null && onRefresh != null)
            IconButton(
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: onRefresh),
          if (local == null)
            IconButton(
              icon: const Icon(Icons.tune_rounded),
              tooltip: 'Filter',
              onPressed: onOpenReport ??
                  () => local == null
                      ? _filter(context)
                      : showUnavailable(context),
            ),
          IconButton(
            icon: const Icon(Icons.ios_share_rounded),
            tooltip: 'Export',
            onPressed: onOpenReport ?? () => showUnavailable(context),
          ),
        ],
      ),
      body: localProgressRefresh(
          onRefresh: local == null ? null : onRefresh,
          child: PageBody(
            children: [
              const Eyebrow('Sessions per week'),
              if (local != null) ...[
                LocalProgressPeriod(progress: local),
                LocalWeeklyChart(progress: local),
              ] else
                Panel(
                  child: SizedBox(
                    height: 160,
                    child: SfCartesianChart(
                      tooltipBehavior: TooltipBehavior(enable: true),
                      plotAreaBorderWidth: 0,
                      primaryXAxis: const CategoryAxis(
                        majorGridLines: MajorGridLines(width: 0),
                        axisLine: AxisLine(width: 0),
                      ),
                      primaryYAxis: const NumericAxis(isVisible: false),
                      series: <CartesianSeries<_WeekCount, String>>[
                        ColumnSeries<_WeekCount, String>(
                          dataSource: data,
                          xValueMapper: (d, _) => d.label,
                          yValueMapper: (d, _) => d.count,
                          color: AppColors.primarySoft,
                          width: 0.5,
                          borderRadius: BorderRadius.circular(5),
                          dataLabelSettings: const DataLabelSettings(
                              isVisible: true,
                              textStyle: TextStyle(fontSize: 10)),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 20),
              const Eyebrow('Log'),
              if (local != null) ...[
                Text(
                    '${local.allTimeSessions} saved sessions · ${local.allTimeRepetitions} full reps · ${local.allTimePartialRepetitions} partial attempts'),
                if (local.records.isEmpty)
                  const Panel(child: Text('No saved camera sessions yet.')),
                ContextualProgressFilter(
                    showDisabledExport: true,
                    onExport: onOpenFilteredReport ??
                        (onOpenReport == null ? null : (_) => onOpenReport!()),
                    progress: local,
                    builder: (filtered) => Column(children: [
                          if (filtered.records.isEmpty)
                            const Text('No captures match these filters.'),
                          ...filtered.records.map((record) =>
                              LocalProgressRecordTile(
                                  record: record,
                                  utcOffset: local.utcOffset,
                                  onOpenWorkout: onOpenWorkout)),
                        ])),
              ] else
                ...context.read<WorkoutRepository>().history.map((r) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Panel(
                        child: Row(
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: AppColors.surfaceAlt,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(Icons.fitness_center_rounded,
                                  size: 19, color: AppColors.primary),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(r.exercise,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium),
                                  Text(
                                    '${_ago(r.date)}  ·  ${r.reps} reps  ·  ${r.durationMin} min',
                                    style:
                                        Theme.of(context).textTheme.bodyMedium,
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              '${r.accuracy}%',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: r.accuracy >= 80
                                    ? AppColors.success
                                    : AppColors.warning,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )),
            ],
          )),
    );
  }

  String _ago(DateTime d) {
    final days = DateTime.now().difference(d).inDays;
    if (days == 0) return 'Today';
    if (days == 1) return 'Yesterday';
    return '$days days ago';
  }

  void _filter(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
            20, 20, 20, 20 + MediaQuery.of(ctx).padding.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Filter', style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 16),
            const Eyebrow('Date range'),
            Wrap(
              spacing: 8,
              children: const [
                Chip(label: Text('Last 7 days')),
                Chip(label: Text('Last 30 days')),
                Chip(label: Text('All time')),
              ],
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                showToast(context, 'Filters applied.');
              },
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeekCount {
  final String label;
  final int count;
  const _WeekCount(this.label, this.count);
}
