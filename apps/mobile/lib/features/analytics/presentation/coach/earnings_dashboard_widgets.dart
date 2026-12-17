part of 'earnings_screen.dart';

class _HeroPatternPainter extends CustomPainter {
  const _HeroPatternPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final strokePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    // Subtle curved rings in top-right
    canvas.drawCircle(
      Offset(size.width * 0.95, -size.height * 0.2),
      size.width * 0.45,
      strokePaint,
    );
    canvas.drawCircle(
      Offset(size.width * 0.95, -size.height * 0.2),
      size.width * 0.65,
      strokePaint,
    );

    // Subtle dynamic athletic arc in bottom-right
    final path = Path()
      ..moveTo(size.width * 0.35, size.height)
      ..quadraticBezierTo(
        size.width * 0.72,
        size.height * 0.55,
        size.width * 1.1,
        size.height * 0.65,
      );
    canvas.drawPath(path, strokePaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _EarningsHero extends StatelessWidget {
  const _EarningsHero({
    required this.total,
    required this.period,
    this.onViewEarnings,
  });

  final String total;
  final String period;
  final VoidCallback? onViewEarnings;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF7024D9), // Premium Vibrant GainPath Purple
            Color(0xFF8D42F3), // Bright athletic energetic purple
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF7024D9).withValues(alpha: 0.25),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: CustomPaint(
        painter: const _HeroPatternPainter(),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'TOTAL EARNED',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                total,
                style: const TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  letterSpacing: -0.6,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(
                    Icons.calendar_today_outlined,
                    size: 13,
                    color: Colors.white.withValues(alpha: 0.8),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      period,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.9),
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
              if (onViewEarnings != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.only(top: 10),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(
                        color: Colors.white.withValues(alpha: 0.15),
                        width: 1,
                      ),
                    ),
                  ),
                  child: InkWell(
                    onTap: onViewEarnings,
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: const [
                          Text(
                            'View All Earnings',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                          SizedBox(width: 4),
                          Icon(
                            Icons.arrow_forward_rounded,
                            size: 15,
                            color: Colors.white,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ReviewSummary extends StatelessWidget {
  const _ReviewSummary({this.rating, this.reviewCount, this.onTap});

  final double? rating;
  final int? reviewCount;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final title =
        rating != null ? '${rating!.toStringAsFixed(1)} / 5' : 'Member rating';
    final subtitle = switch (reviewCount) {
      null => 'Reviews unavailable',
      0 => 'No reviews yet',
      final count => _count(count, 'review'),
    };

    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.hairline),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7), // warm amber tint
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.star_rounded,
                  size: 22,
                  color: Color(0xFFD97706),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: AppColors.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: const [
                    Text(
                      'View Reviews',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                    SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: AppColors.primary,
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RetentionPanel extends StatelessWidget {
  const _RetentionPanel({required this.retention});

  final _BookingRetention? retention;

  @override
  Widget build(BuildContext context) {
    final stats = retention;
    final percent = stats?.percentage;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const _TileIcon(
                icon: Icons.pie_chart_outline_rounded,
                background: AppColors.primaryTint,
                foreground: AppColors.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Booking Retention Rate',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    if (stats != null && stats.total > 0)
                      Text(
                        '${stats.retained} of ${stats.total} bookings retained',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: AppColors.inkSoft,
                        ),
                      ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.primaryTint,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  percent == null ? '—' : '$percent%',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primaryDark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (stats == null)
            const Text(
              'Booking records are currently unavailable.',
              style: TextStyle(fontSize: 12, color: AppColors.inkSoft),
            )
          else if (stats.total == 0)
            const Text(
              'No recorded bookings in this period.',
              style: TextStyle(fontSize: 12, color: AppColors.inkSoft),
            )
          else ...[
            // Compact Status Distribution Bar
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: SizedBox(
                height: 8,
                child: Row(
                  children: [
                    if (stats.confirmed > 0)
                      Expanded(
                        flex: stats.confirmed,
                        child: Container(color: const Color(0xFF7024D9)),
                      ),
                    if (stats.completed > 0)
                      Expanded(
                        flex: stats.completed,
                        child: Container(color: const Color(0xFF10B981)),
                      ),
                    if (stats.cancelled > 0)
                      Expanded(
                        flex: stats.cancelled,
                        child: Container(color: const Color(0xFFF59E0B)),
                      ),
                    if (stats.expired > 0)
                      Expanded(
                        flex: stats.expired,
                        child: Container(color: const Color(0xFFCBD5E1)),
                      ),
                    if (stats.refunded > 0)
                      Expanded(
                        flex: stats.refunded,
                        child: Container(color: const Color(0xFFEF4444)),
                      ),
                    if (stats.pending > 0)
                      Expanded(
                        flex: stats.pending,
                        child: Container(color: const Color(0xFFC084FC)),
                      ),
                    if (stats.other > 0)
                      Expanded(
                        flex: stats.other,
                        child: Container(color: const Color(0xFFE2E8F0)),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            // Status breakdown legend chips
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                _StatusDot(
                  color: const Color(0xFF7024D9),
                  label: '${stats.confirmed} confirmed',
                ),
                _StatusDot(
                  color: const Color(0xFF10B981),
                  label: '${stats.completed} completed',
                ),
                _StatusDot(
                  color: const Color(0xFFF59E0B),
                  label: '${stats.cancelled} cancelled',
                ),
                if (stats.expired > 0)
                  _StatusDot(
                    color: const Color(0xFF94A3B8),
                    label: '${stats.expired} expired',
                  ),
                if (stats.refunded > 0)
                  _StatusDot(
                    color: const Color(0xFFEF4444),
                    label: '${stats.refunded} refunded',
                  ),
                if (stats.pending > 0)
                  _StatusDot(
                    color: const Color(0xFFC084FC),
                    label: '${stats.pending} pending',
                  ),
                if (stats.other > 0)
                  _StatusDot(
                    color: const Color(0xFF64748B),
                    label: '${stats.other} other',
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: AppColors.ink,
          ),
        ),
      ],
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.title,
    required this.value,
    this.detail,
  });

  final String title;
  final String value;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.inkSoft,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
              letterSpacing: -0.3,
            ),
          ),
          if (detail != null) ...[
            const SizedBox(height: 3),
            Text(
              detail!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: AppColors.inkSoft,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EarningsTrend extends StatelessWidget {
  const _EarningsTrend({
    required this.periods,
    required this.selected,
    required this.grouping,
    required this.onSelect,
    required this.onChangeGrouping,
    this.onViewPeriod,
  });

  final List<_EarningsPeriod> periods;
  final _EarningsPeriod selected;
  final _PeriodGrouping grouping;
  final ValueChanged<_EarningsPeriod> onSelect;
  final ValueChanged<_PeriodGrouping> onChangeGrouping;
  final void Function(String firstDate, String throughDate)? onViewPeriod;

  @override
  Widget build(BuildContext context) {
    final zeroPeriods =
        periods.where((period) => period.totalMinor == 0).toList();
    const axisStyle = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w500,
      color: AppColors.inkSoft,
    );

    // Selected bar uses vibrant athletic GainPath Accent Orange (#FF7A00),
    // while unselected bars use a clean soft purple (#DDD6FE).
    Color periodColor(_EarningsPeriod period) => period.id == selected.id
        ? const Color(0xFFFF7A00)
        : const Color(0xFFDDD6FE);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Compact Segmented Control
          SizedBox(
            height: 36,
            child: SegmentedButton<_PeriodGrouping>(
              style: ButtonStyle(
                visualDensity: VisualDensity.compact,
                padding: WidgetStateProperty.all(
                  const EdgeInsets.symmetric(horizontal: 16),
                ),
              ),
              segments: [
                for (final value in _PeriodGrouping.values)
                  ButtonSegment(
                    value: value,
                    label: Text(
                      value.label,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
              showSelectedIcon: false,
              selected: {grouping},
              onSelectionChanged: (values) => onChangeGrouping(values.single),
            ),
          ),
          const SizedBox(height: 10),
          // Chart
          ExcludeSemantics(
            child: SizedBox(
              height: 148,
              child: SfCartesianChart(
                tooltipBehavior: TooltipBehavior(enable: true, builder: (data, point, series, pointIndex, seriesIndex) => Padding(padding: const EdgeInsets.all(8), child: Text('${data.id} – ${data.throughDate} · Earnings: MYR ${(data.totalMinor / 100).toStringAsFixed(2)}', style: const TextStyle(color: Colors.white)))),
                plotAreaBorderWidth: 0,
                margin: EdgeInsets.zero,
                primaryXAxis: CategoryAxis(
                  labelStyle: axisStyle,
                  majorGridLines: const MajorGridLines(width: 0),
                  majorTickLines: const MajorTickLines(size: 0),
                  axisLine: const AxisLine(color: AppColors.hairline),
                  labelIntersectAction: AxisLabelIntersectAction.hide,
                ),
                primaryYAxis: NumericAxis(
                  minimum: 0,
                  maximum: zeroPeriods.length == periods.length ? 1 : null,
                  labelFormat: 'RM {value}',
                  labelStyle: axisStyle,
                  axisLine: const AxisLine(width: 0),
                  majorGridLines: const MajorGridLines(
                    width: 1,
                    color: AppColors.hairline,
                  ),
                  majorTickLines: const MajorTickLines(size: 0),
                ),
                series: <CartesianSeries<_EarningsPeriod, String>>[
                  ColumnSeries<_EarningsPeriod, String>(
                    dataSource: periods,
                    xValueMapper: (period, _) => period.axisLabel(grouping),
                    yValueMapper: (period, _) => period.totalMinor / 100,
                    pointColorMapper: (period, _) => periodColor(period),
                    width: 0.45,
                    animationDuration: 0,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(6),
                    ),
                    onPointTap: (details) {
                      final index = details.pointIndex;
                      if (index != null) onSelect(periods[index]);
                    },
                  ),
                  if (zeroPeriods.isNotEmpty)
                    ScatterSeries<_EarningsPeriod, String>(
                      dataSource: zeroPeriods,
                      xValueMapper: (period, _) => period.axisLabel(grouping),
                      yValueMapper: (_, __) => 0,
                      pointColorMapper: (period, _) => periodColor(period),
                      animationDuration: 0,
                      markerSettings:
                          const MarkerSettings(width: 6, height: 6),
                      onPointTap: (details) {
                        final index = details.pointIndex;
                        if (index != null) onSelect(zeroPeriods[index]);
                      },
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          // Compact Selected Period Summary Row
          Container(
            decoration: BoxDecoration(
              color: AppColors.surfaceAlt,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: AppColors.hairline.withValues(alpha: 0.8)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DropdownButtonHideUnderline(
                        child: DropdownButton<_EarningsPeriod>(
                          key: const ValueKey('coach-earnings-period'),
                          isDense: true,
                          value: selected,
                          icon: const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 18,
                            color: AppColors.inkSoft,
                          ),
                          items: [
                            for (final period in periods)
                              DropdownMenuItem(
                                value: period,
                                child: Text(
                                  period.label,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.ink,
                                  ),
                                ),
                              ),
                          ],
                          onChanged: (period) {
                            if (period != null) onSelect(period);
                          },
                        ),
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        spacing: 8,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            _money(selected.totalMinor),
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                          Text(
                            _count(selected.eligibleCount, 'eligible session'),
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.inkSoft,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (onViewPeriod != null)
                  InkWell(
                    onTap: () =>
                        onViewPeriod!(selected.id, selected.throughDate),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: const [
                          Text(
                            'View Sessions',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          ),
                          SizedBox(width: 2),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 15,
                            color: AppColors.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RecentSessionsHeading extends StatelessWidget {
  const _RecentSessionsHeading({this.onViewAll});

  final VoidCallback? onViewAll;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          const Expanded(child: Eyebrow('Recent sessions')),
          if (onViewAll != null)
            InkWell(
              onTap: onViewAll,
              borderRadius: BorderRadius.circular(6),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Text(
                  'View All Sessions',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ),
        ],
      );
}

class _SummaryRows extends StatelessWidget {
  const _SummaryRows({required this.children});

  final List<_SummaryRow> children;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: Column(
            children: [
              for (var index = 0; index < children.length; index++) ...[
                if (index != 0)
                  const Divider(
                    height: 1,
                    thickness: 1,
                    indent: 62,
                    endIndent: 14,
                    color: AppColors.hairline,
                  ),
                children[index],
              ],
            ],
          ),
        ),
      );
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.icon,
    required this.title,
    required this.description,
    this.amount,
    this.amountLabel,
    this.status,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final String? amount;
  final String? amountLabel;
  final String? status;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            _TileIcon(
              icon: icon,
              background: AppColors.primaryTint,
              foreground: AppColors.primary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    description,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.inkSoft,
                    ),
                  ),
                  if (status != null) ...[
                    const SizedBox(height: 3),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: status!.toLowerCase().contains('completed')
                            ? const Color(0xFFECFDF5)
                            : AppColors.primaryTint,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        status!,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: status!.toLowerCase().contains('completed')
                              ? const Color(0xFF059669)
                              : AppColors.primaryDark,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (amount != null) ...[
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    amount!,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  if (amountLabel != null)
                    Text(
                      amountLabel!,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: AppColors.inkSoft,
                      ),
                    ),
                ],
              ),
            ],
            if (onTap != null) ...[
              const SizedBox(width: 6),
              const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: Color(0xFFB4ACCE),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TileIcon extends StatelessWidget {
  const _TileIcon({
    required this.icon,
    this.background = AppColors.primaryTint,
    this.foreground = AppColors.primaryDark,
  });

  final IconData icon;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 20, color: foreground),
        ),
      );
}
