import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../tokens/app_theme.dart';
import 'chart_datum.dart';

class TrendChart extends StatefulWidget {
  const TrendChart(this.values,
      {super.key,
      this.labels,
      this.seriesLabel = 'Value',
      this.unit = '',
      this.decimalPlaces = 0,
      this.color = AppColors.primary})
      : data = null;
  const TrendChart.data(this.data, {super.key, this.color = AppColors.primary})
      : values = const [],
        labels = null,
        seriesLabel = 'Value',
        decimalPlaces = 0,
        unit = '';
  final List<int> values;
  final List<ChartDatum>? data;
  final List<String>? labels;
  final String seriesLabel, unit;
  final int decimalPlaces;
  final Color color;
  @override
  State<TrendChart> createState() => _TrendChartState();
}

class _TrendChartState extends State<TrendChart> {
  final _focus = FocusNode();
  int? _selected;
  List<ChartDatum> get _rows =>
      widget.data ??
      [
        for (var i = 0; i < widget.values.length; i++)
          ChartDatum(
              categoryLabel: i < (widget.labels?.length ?? 0)
                  ? widget.labels![i]
                  : 'Observation ${i + 1}',
              seriesLabel: widget.seriesLabel,
              value: widget.values[i],
              unit: widget.unit,
              decimalPlaces: widget.decimalPlaces)
      ];
  void _select(double x, double width) {
    final n = _rows.length;
    if (n == 0 || width <= 0) return;
    final index = n == 1 ? 0 : (x / width * (n - 1)).round().clamp(0, n - 1);
    if (_selected != index) setState(() => _selected = index);
  }

  @override
  void didUpdateWidget(TrendChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    _selected = null;
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final current =
        _selected != null && _selected! < rows.length ? rows[_selected!] : null;
    return SizedBox(
        height: 150,
        width: double.infinity,
        child: Focus(
          focusNode: _focus,
          onFocusChange: (focused) {
            if (focused && rows.isNotEmpty && _selected == null) {
              setState(() => _selected = 0);
            }
          },
          onKeyEvent: (_, event) {
            if (event is! KeyDownEvent || rows.isEmpty) {
              return KeyEventResult.ignored;
            }
            final key = event.logicalKey;
            final delta = key == LogicalKeyboardKey.arrowLeft
                ? -1
                : key == LogicalKeyboardKey.arrowRight
                    ? 1
                    : 0;
            if (delta == 0) return KeyEventResult.ignored;
            setState(() => _selected =
                ((_selected ?? (delta > 0 ? -1 : rows.length)) + delta)
                    .clamp(0, rows.length - 1));
            return KeyEventResult.handled;
          },
          child: LayoutBuilder(
              builder: (context, bounds) => MouseRegion(
                    onHover: (e) =>
                        _select(e.localPosition.dx, bounds.maxWidth),
                    onExit: (_) => setState(() => _selected = null),
                    child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: (e) {
                          _focus.requestFocus();
                          _select(e.localPosition.dx, bounds.maxWidth);
                        },
                        onHorizontalDragUpdate: (e) =>
                            _select(e.localPosition.dx, bounds.maxWidth),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                  child: Semantics(
                                      label:
                                          'Trend chart. ${rows.length} observations. Use arrow keys to inspect.',
                                      child: CustomPaint(
                                          painter: _TrendPainter(
                                              rows, widget.color, _selected)))),
                              const SizedBox(height: 4),
                              Semantics(
                                  liveRegion: true,
                                  child: Text(
                                      rows.isEmpty
                                          ? 'No chart data'
                                          : current?.description ??
                                              'Hover, tap or use arrow keys to inspect values.',
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 12,
                                          color: AppColors.inkSoft))),
                            ])),
                  )),
        ));
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter(this.rows, this.color, this.selected);
  final List<ChartDatum> rows;
  final Color color;
  final int? selected;
  @override
  void paint(Canvas canvas, Size size) {
    final values = rows
        .map((r) => r.value)
        .whereType<num>()
        .where((n) => n.isFinite)
        .toList();
    if (values.isEmpty || size.isEmpty) return;
    final max = values.reduce((a, b) => a > b ? a : b).toDouble(),
        min = values.reduce((a, b) => a < b ? a : b).toDouble();
    final range = max == min ? 1 : max - min;
    if (values.length == rows.length && rows.length > 1) {
      final fill = Path()..moveTo(0, size.height);
      for (var i = 0; i < rows.length; i++) {
        fill.lineTo(
            size.width * i / (rows.length - 1),
            size.height -
                8 -
                (rows[i].value! - min) /
                    range *
                    (size.height - 16).clamp(0, double.infinity));
      }
      fill.lineTo(size.width, size.height);
      fill.close();
      canvas.drawPath(
          fill,
          Paint()
            ..shader = LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  color.withValues(alpha: .20),
                  color.withValues(alpha: 0)
                ]).createShader(Offset.zero & size));
    }
    final path = Path();
    var connected = false;
    for (var i = 0; i < rows.length; i++) {
      final value = rows[i].value;
      if (value == null || !value.isFinite) {
        connected = false;
        continue;
      }
      final x = rows.length == 1
          ? size.width / 2
          : size.width * i / (rows.length - 1);
      final y = size.height -
          8 -
          (value - min) / range * (size.height - 16).clamp(0, double.infinity);
      if (connected) {
        path.lineTo(x, y);
      } else {
        path.moveTo(x, y);
        connected = true;
      }
      canvas.drawCircle(
          Offset(x, y), i == selected ? 5 : 3.5, Paint()..color = color);
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..strokeWidth = 2.5
          ..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(_TrendPainter old) =>
      old.rows != rows || old.color != color || old.selected != selected;
}
