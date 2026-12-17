import 'package:flutter/material.dart';
import 'package:gainpath_domain/analytics.dart';
import 'package:intl/intl.dart';
import 'package:syncfusion_flutter_charts/charts.dart';
import '../../domain/weight_history_report.dart';
import '../../domain/weight_trend_report.dart';

/// The two weight display sections only. Recording and BMI stay in their host.
class WeightTrackingSections extends StatefulWidget {
  const WeightTrackingSections(
      {super.key,
      required this.entries,
      this.historyMore = false,
      this.loading = false,
      this.unavailable = false,
      this.onLoadMore,
      this.onLoadAll,
      this.now});
  final List<MemberMeasurement> entries;
  final bool historyMore, loading, unavailable;
  final VoidCallback? onLoadMore;
  final Future<void> Function()? onLoadAll;
  final DateTime Function()? now;
  @override
  State<WeightTrackingSections> createState() => _WeightTrackingSectionsState();
}

class _WeightTrackingSectionsState extends State<WeightTrackingSections> {
  WeightTrendRange _range = WeightTrendRange.month;
  bool _expanded = false;
  String? _selectedId;

  void _selectRange(WeightTrendRange range) {
    setState(() {
      _range = range;
      _selectedId = null;
    });
    if (widget.historyMore) widget.onLoadAll?.call();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final history = WeightHistoryReport(widget.entries);
    final trend = WeightTrendReport(widget.entries,
        range: _range, now: widget.now?.call() ?? DateTime.now());
    final visible =
        _expanded ? history.entries : history.entries.take(5).toList();
    final selected =
        trend.entries.where((entry) => entry.id == _selectedId).firstOrNull ??
            trend.entries.firstOrNull;
    final current = history.entries.firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 20),
      _card(context,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Weight trend',
                style: text.titleMedium?.copyWith(color: colors.onSurface)),
            const SizedBox(height: 16),
            Text('Current weight',
                style:
                    text.bodyMedium?.copyWith(color: colors.onSurfaceVariant)),
            const SizedBox(height: 4),
            Wrap(
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Text(
                      current == null
                          ? '— kg'
                          : '${current.weightKg.toStringAsFixed(1)} kg',
                      key: const ValueKey('trend-current-weight'),
                      style: text.headlineMedium?.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w700)),
                  Text(
                      '${WeightHistoryReport.formatChange(trend.changeGrams)} · ${_range.label}',
                      key: const ValueKey('trend-period-change'),
                      style: text.bodyMedium
                          ?.copyWith(color: colors.onSurfaceVariant)),
                ]),
            if (current != null)
              Text('Latest · ${measurementMytLabel(current.measuredAtMillis)}',
                  style:
                      text.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
            const SizedBox(height: 16),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final range in WeightTrendRange.values)
                ChoiceChip(
                    label: Text(range.label),
                    selected: _range == range,
                    showCheckmark: false,
                    onSelected: (_) => _selectRange(range)),
            ]),
            if (widget.loading)
              const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: LinearProgressIndicator()),
            if (widget.historyMore)
              Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                      'Based on loaded records. Older measurements are still available.',
                      style: text.bodySmall
                          ?.copyWith(color: colors.onSurfaceVariant))),
            if (widget.historyMore && widget.onLoadAll != null)
              TextButton(
                  onPressed: widget.loading ? null : () => widget.onLoadAll!(),
                  child: const Text('Load remaining history')),
            const SizedBox(height: 16),
            if (trend.entries.isEmpty && widget.loading)
              _empty(context, 'Loading measurements',
                  'Your recorded history is being loaded.'),
            if (trend.entries.isEmpty && !widget.loading && widget.unavailable)
              _empty(context, 'Measurements unavailable',
                  'Use Retry history above to load your saved records.'),
            if (trend.entries.isEmpty && !widget.loading && !widget.unavailable)
              _empty(
                  context,
                  history.entries.isEmpty
                      ? 'Your weight journey starts here'
                      : widget.historyMore
                          ? 'No loaded measurements in this range'
                          : 'No measurements in this range',
                  history.entries.isEmpty
                      ? 'Use Record weight above to add your first measurement.'
                      : 'Try another time range or record a new measurement.'),
            if (trend.entries.length == 1)
              _empty(context, 'Your starting point',
                  'Record another measurement to see change over time.'),
            if (trend.entries.length > 1) ...[
              Semantics(
                  label:
                      'Weight chart with ${trend.entries.length} actual measurements. Tap a point to inspect it.',
                  child: SizedBox(height: 210, child: _chart(context, trend))),
              if (selected != null)
                Semantics(
                    liveRegion: true,
                    child: Container(
                        key: const ValueKey('weight-point-detail'),
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                            color: colors.primary.withValues(alpha: .06),
                            borderRadius: BorderRadius.circular(12)),
                        child: Text(
                            '${selected.weightKg.toStringAsFixed(1)} kg · ${measurementMytLabel(selected.measuredAtMillis)}',
                            style: text.bodyMedium
                                ?.copyWith(color: colors.onSurface)))),
            ],
            if (trend.entries.isNotEmpty) ...[
              const SizedBox(height: 16),
              Wrap(spacing: 24, runSpacing: 12, children: [
                _stat(context, 'Highest', trend.highestKg!),
                _stat(context, 'Lowest', trend.lowestKg!),
                _stat(context, 'Average', trend.averageKg!),
              ]),
              const SizedBox(height: 12),
              Text(
                  '${trend.entries.length} measurements · ${_range.label} ${widget.historyMore ? '(loaded records)' : ''}',
                  style:
                      text.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
            ],
          ])),
      const SizedBox(height: 20),
      _card(context,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Weight history',
                      style:
                          text.titleMedium?.copyWith(color: colors.onSurface)),
                  if (history.entries.length > 5 ||
                      widget.historyMore ||
                      _expanded)
                    TextButton(
                        onPressed: () {
                          setState(() => _expanded = !_expanded);
                          if (_expanded && widget.historyMore) {
                            widget.onLoadAll?.call();
                          }
                        },
                        child: Text(_expanded ? 'Show less' : 'View all')),
                ]),
            if (history.entries.isEmpty &&
                !widget.loading &&
                !widget.unavailable)
              _empty(context, 'No weight records yet',
                  'Your measurements will appear here after you record them.'),
            for (var index = 0; index < visible.length; index++) ...[
              if (index > 0)
                Divider(height: 1, thickness: .5, color: colors.outlineVariant),
              _historyRow(context, visible[index],
                  history.changeById[visible[index].id]),
            ],
            if (widget.historyMore && _expanded)
              TextButton(
                  onPressed: widget.loading ? null : widget.onLoadMore,
                  child: Text(
                      widget.loading ? 'Loading…' : 'Load older measurements')),
          ])),
    ]);
  }

  Widget _chart(BuildContext context, WeightTrendReport trend) {
    final colors = Theme.of(context).colorScheme;
    final points = trend.entries.reversed.toList();
    final span = trend.axisEnd.difference(trend.axisStart);
    final firstMyt = measurementMyt(trend.entries.last.measuredAtMillis);
    final lastMyt = measurementMyt(trend.entries.first.measuredAtMillis);
    final tickFormat = DateFormat(firstMyt.year != lastMyt.year
        ? 'd MMM yy'
        : span.inDays < 1
            ? 'HH:mm'
            : span.inDays > 365
                ? 'MMM yy'
                : 'd MMM');
    return SfCartesianChart(
      plotAreaBorderWidth: 0,
      margin: const EdgeInsets.only(top: 8, bottom: 4, right: 8),
      primaryXAxis: DateTimeAxis(
          minimum: trend.axisStart,
          maximum: trend.axisEnd,
          rangePadding: ChartRangePadding.none,
          desiredIntervals: 3,
          dateFormat: tickFormat,
          // Syncfusion otherwise formats in the device timezone. Preserve raw
          // epochs in points/bounds; convert exactly once in display labels.
          axisLabelFormatter: (details) => ChartAxisLabel(
              tickFormat.format(measurementMyt(details.value.round())),
              details.textStyle),
          majorGridLines: const MajorGridLines(width: 0),
          majorTickLines: const MajorTickLines(size: 0),
          axisLine: const AxisLine(width: 0),
          labelStyle: TextStyle(fontSize: 11, color: colors.onSurfaceVariant)),
      primaryYAxis: NumericAxis(
          minimum: trend.yMinimum,
          maximum: trend.yMaximum,
          rangePadding: ChartRangePadding.none,
          desiredIntervals: 3,
          decimalPlaces: 1,
          majorGridLines:
              MajorGridLines(width: .5, color: colors.outlineVariant),
          majorTickLines: const MajorTickLines(size: 0),
          axisLine: const AxisLine(width: 0),
          labelStyle: TextStyle(fontSize: 11, color: colors.onSurfaceVariant)),
      tooltipBehavior: TooltipBehavior(
          enable: true,
          activationMode: ActivationMode.singleTap,
          builder: (data, point, series, pointIndex, seriesIndex) {
            final entry = data as MemberMeasurement;
            return Padding(
                padding: const EdgeInsets.all(10),
                child: Text(
                    '${entry.weightKg.toStringAsFixed(1)} kg\n${measurementMytLabel(entry.measuredAtMillis)}',
                    style: TextStyle(color: colors.onInverseSurface)));
          },
          color: colors.inverseSurface),
      series: <CartesianSeries<MemberMeasurement, DateTime>>[
        AreaSeries<MemberMeasurement, DateTime>(
            dataSource: points,
            xValueMapper: (entry, _) => DateTime.fromMillisecondsSinceEpoch(
                entry.measuredAtMillis,
                isUtc: true),
            yValueMapper: (entry, _) => entry.weightKg,
            color: colors.primary.withValues(alpha: .06),
            borderWidth: 0,
            enableTooltip: false,
            animationDuration: 0),
        LineSeries<MemberMeasurement, DateTime>(
            name: 'Weight',
            dataSource: points,
            xValueMapper: (entry, _) => DateTime.fromMillisecondsSinceEpoch(
                entry.measuredAtMillis,
                isUtc: true),
            yValueMapper: (entry, _) => entry.weightKg,
            color: colors.primary,
            width: 2,
            animationDuration: 0,
            markerSettings:
                const MarkerSettings(isVisible: true, height: 7, width: 7),
            onPointTap: (details) {
              final index = details.pointIndex;
              if (index != null && index >= 0 && index < points.length) {
                setState(() => _selectedId = points[index].id);
              }
            }),
      ],
    );
  }

  Widget _historyRow(
      BuildContext context, MemberMeasurement entry, int? change) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final value =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${entry.weightKg.toStringAsFixed(1)} kg',
          style: text.titleMedium
              ?.copyWith(color: colors.onSurface, fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      Text(measurementMytLabel(entry.measuredAtMillis),
          style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
      const SizedBox(height: 2),
      Text(
          entry.sourceWorkoutId == null
              ? 'Weight record · self-reported'
              : 'Post-workout · self-reported',
          style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
    ]);
    final delta = Semantics(
        label:
            'Change since previous measurement: ${WeightHistoryReport.formatChange(change)}',
        child: Text(WeightHistoryReport.formatChange(change),
            style: text.labelLarge?.copyWith(color: colors.onSurfaceVariant)));
    return Padding(
        key: ValueKey('weight-record-${entry.id}'),
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: .07),
                  borderRadius: BorderRadius.circular(12)),
              child: Icon(Icons.monitor_weight_outlined,
                  size: 20, color: colors.primary)),
          const SizedBox(width: 12),
          Expanded(child: LayoutBuilder(builder: (context, constraints) {
            if (constraints.maxWidth < 260 ||
                MediaQuery.textScalerOf(context).scale(14) > 20) {
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [value, const SizedBox(height: 8), delta]);
            }
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: value),
              const SizedBox(width: 12),
              delta
            ]);
          })),
        ]));
  }

  Widget _card(BuildContext context, {required Widget child}) {
    final colors = Theme.of(context).colorScheme;
    return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(24),
            border:
                Border.all(color: colors.outlineVariant.withValues(alpha: .6))),
        child: child);
  }

  Widget _empty(BuildContext context, String title, String subtitle) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: text.titleSmall?.copyWith(color: colors.onSurface)),
          const SizedBox(height: 6),
          Text(subtitle,
              style: text.bodyMedium?.copyWith(color: colors.onSurfaceVariant)),
        ]));
  }

  Widget _stat(BuildContext context, String label, double value) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label,
          style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
      const SizedBox(height: 4),
      Text('${value.toStringAsFixed(1)} kg',
          style: text.titleSmall?.copyWith(color: colors.onSurface)),
    ]);
  }
}
