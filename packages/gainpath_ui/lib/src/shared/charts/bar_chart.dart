import 'package:flutter/material.dart';
import '../../tokens/app_theme.dart';
import 'chart_datum.dart';

class BarChart extends StatelessWidget {
  const BarChart(this.values,
      {super.key,
      this.labels,
      this.color = AppColors.primary,
      this.height = 140,
      this.seriesLabel = 'Value',
      this.unit = ''})
      : data = null;
  const BarChart.data(this.data,
      {super.key, this.color = AppColors.primary, this.height = 140})
      : values = const [],
        labels = null,
        seriesLabel = 'Value',
        unit = '';
  final List<int> values;
  final List<ChartDatum>? data;
  final List<String>? labels;
  final Color color;
  final double height;
  final String seriesLabel, unit;
  @override
  Widget build(BuildContext context) {
    final rows = data ??
        [
          for (var i = 0; i < values.length; i++)
            ChartDatum(
                categoryLabel: i < (labels?.length ?? 0)
                    ? labels![i]
                    : 'Observation ${i + 1}',
                seriesLabel: seriesLabel,
                value: values[i],
                unit: unit)
        ];
    final numbers =
        rows.map((r) => r.value).whereType<num>().where((v) => v.isFinite);
    final maximum = numbers.fold<num>(1, (a, b) => a > b ? a : b);
    if (rows.isEmpty) {
      return SizedBox(
          height: height, child: const Center(child: Text('No chart data')));
    }
    return SizedBox(
        height: height,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (var i = 0; i < rows.length; i++)
            Expanded(
                child: _BarTarget(
                    datum: rows[i],
                    child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              if (rows[i].value?.isFinite ?? false)
                                Container(
                                    height: (height - 22) *
                                        ((rows[i].value ?? 0) / maximum)
                                            .clamp(.02, 1),
                                    decoration: BoxDecoration(
                                        color: rows[i].value == null
                                            ? AppColors.hairline
                                            : color,
                                        borderRadius:
                                            const BorderRadius.vertical(
                                                top: Radius.circular(4)))),
                              if (!(rows[i].value?.isFinite ?? false))
                                const Text('—',
                                    style: TextStyle(color: AppColors.inkSoft)),
                              if (labels != null && i < labels!.length) ...[
                                const SizedBox(height: 6),
                                Text(labels![i],
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 9.5,
                                        color: AppColors.inkSoft)),
                              ],
                            ]))))
        ]));
  }
}

class _BarTarget extends StatefulWidget {
  const _BarTarget({required this.datum, required this.child});
  final ChartDatum datum;
  final Widget child;
  @override
  State<_BarTarget> createState() => _BarTargetState();
}

class _BarTargetState extends State<_BarTarget> {
  final _tooltip = GlobalKey<TooltipState>();
  @override
  Widget build(BuildContext context) => Tooltip(
      key: _tooltip,
      message: widget.datum.description,
      waitDuration: Duration.zero,
      triggerMode: TooltipTriggerMode.tap,
      child: Semantics(
          label: widget.datum.description,
          button: true,
          child: InkWell(
              onTap: () => _tooltip.currentState?.ensureTooltipVisible(),
              onFocusChange: (focused) {
                if (focused) _tooltip.currentState?.ensureTooltipVisible();
              },
              child: widget.child)));
}
