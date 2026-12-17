import 'package:gainpath_admin_web/shared/presentation/admin_page_heading.dart';
import 'package:flutter/material.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gainpath_domain/analytics.dart';
import 'package:gainpath_domain/gainpath_domain.dart' show AuthSession;

import '../../application/admin_reporting_cubit.dart';
import 'admin_reporting_feedback.dart';
import '../../application/admin_reporting_gateway.dart';
import '../../application/admin_operational_metrics.dart';
import 'original_report_data_widgets.dart';
import 'admin_workout_analytics.dart';
import 'unified_business_section.dart';
import 'business_dashboard.dart';

/// AD-M12.1 — View Admin Dashboard.
class AdminDashboardScreen extends StatefulWidget {
  /// Lets the shell jump straight to the Refunds sidebar page (and a
  /// specific claim within it) instead of pushing a screen — this
  /// dashboard has no way to change the shell's own selection itself.
  final VoidCallback? onOpenRefunds;
  final VoidCallback? onOpenCoaches;
  final VoidCallback? onProcessVoucher;
  final bool live;
  final AuthSession? liveSession;

  const AdminDashboardScreen({
    super.key,
    this.onOpenRefunds,
    this.onOpenCoaches,
    this.onProcessVoucher,
    this.live = false,
    this.liveSession,
  });

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  bool _operational = false;
  static const _ranges = ['Today', 'This week', 'This month', 'Last 90 days'];
  String _range = 'Last 90 days';
  AdminReportingCubit? _reportingCubit;

  static const _revenueTrend = [
    18200,
    19400,
    21000,
    20600,
    22800,
    23400,
    24180
  ];

  static const _activity = [
    [
      'Hafiz Aziz uploaded a certification document',
      '2h ago',
      Icons.workspace_premium_rounded,
      AppColors.warning
    ],
    [
      'Farid Zainal requested a refund on TXN-2041',
      '3h ago',
      Icons.receipt_long_rounded,
      AppColors.danger
    ],
    [
      'New booking — Priya Menon with Daniel Wong',
      '5h ago',
      Icons.event_available_rounded,
      AppColors.primary
    ],
    [
      'Voucher GP-4K7M-92XA redeemed at the desk',
      '6h ago',
      Icons.card_giftcard_rounded,
      AppColors.success
    ],
    [
      '12 members completed a tracked workout',
      '8h ago',
      Icons.fitness_center_rounded,
      AppColors.primary
    ],
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_reportingCubit == null && widget.live) {
      try {
        final gateway = context.read<AdminReportingGateway>();
        _operational = gateway is OperationalAdminReportingGateway;
        _reportingCubit = AdminReportingCubit(
            gateway: gateway, initialQuery: _rangeQuery(_range))
          ..load();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _reportingCubit?.close();
    super.dispose();
  }

  AdminReportQuery _rangeQuery(String range) {
    if (_operational) {
      final local = DateTime.now().toUtc().add(adminReportZone);
      final days = range == 'Today'
          ? 1
          : range == 'This week'
              ? local.weekday
              : range == 'Last 90 days'
                  ? adminDefaultReportDays
                  : local.day;
      return operationalDateQuery(DateTime.now(), days: days);
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = range == 'Today'
        ? today
        : range == 'This week'
            ? today.subtract(Duration(days: now.weekday - 1))
            : range == 'Last 90 days'
                ? today.subtract(const Duration(days: 89))
                : DateTime(now.year, now.month, 1);
    return AdminReportQuery(range: DateTimeRange(start: start, end: now));
  }

  void _onRangeSelected(String value) {
    setState(() => _range = value);
    _reportingCubit?.load(_rangeQuery(value));
  }

  List<List<String>> _getKpis(AdminReportingSnapshot? snapshot) {
    if (!widget.live) {
      return context.read<AnalyticsRepository>().adminStats;
    }
    final totalRev = snapshot?.totalRevenue;
    final revenue = totalRev != null
        ? '${totalRev.currency} ${(totalRev.minorUnits / 100).toStringAsFixed(2)}'
        : 'RM —';
    final members = snapshot?.activeMembersCount != null
        ? '${snapshot!.activeMembersCount}'
        : '—';
    final bookings = snapshot?.totalBookingsCount != null
        ? '${snapshot!.totalBookingsCount}'
        : '—';
    return [
      [_operational ? 'Cleared collections' : 'Total revenue', revenue, '—'],
      [
        _operational ? 'Current active Members' : 'Active members',
        members,
        '—'
      ],
      ['Bookings created', bookings, '—'],
      [
        'Current active Coaches',
        snapshot?.activeCoachesCount?.toString() ?? '-',
        '-'
      ],
    ];
  }

  List<int> _getHourlySessions(AdminReportingSnapshot? snapshot) {
    if (!widget.live) return context.read<AnalyticsRepository>().usageByHour;
    final series = snapshot?.hourlySessions;
    if (series == null || series.any((p) => p.value is! int || p.value < 0)) {
      return const [];
    }
    return series.map((point) => point.value.toInt()).toList();
  }

  List<num> _getRevenueTrend(AdminReportingSnapshot? snapshot) {
    if (!widget.live) {
      return _revenueTrend;
    }
    if (snapshot?.revenueTrend != null && snapshot!.revenueTrend!.length >= 2) {
      return snapshot.revenueTrend!.map((p) => p.value).toList();
    }
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    if (_reportingCubit != null) {
      return BlocBuilder<AdminReportingCubit, AdminReportingState>(
        bloc: _reportingCubit,
        builder: (context, reportingState) => _buildContent(
            context,
            reportingState.snapshot?.isAvailable == true
                ? reportingState.snapshot
                : null,
            reportingState: reportingState),
      );
    }
    return _buildContent(context, null);
  }

  Widget _buildContent(BuildContext context, AdminReportingSnapshot? snapshot,
      {AdminReportingState? reportingState}) {
    final gateway = widget.live ? context.read<AdminReportingGateway>() : null;
    if (reportingState != null &&
        gateway is UnifiedAdminReportingPresentation &&
        (gateway as UnifiedAdminReportingPresentation).unified) {
      return Scaffold(
          backgroundColor: Colors.transparent,
          body: BusinessDashboard(
              state: reportingState,
              range: _range,
              ranges: _ranges,
              onRange: _onRangeSelected,
              onRefresh: _reportingCubit!.refresh));
    }
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 1100;
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (reportingState != null)
                  AdminReportingFeedback(
                      state: reportingState, onRetry: _reportingCubit!.refresh),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.live
                                ? (widget.liveSession?.organizationId
                                            .isNotEmpty ==
                                        true
                                    ? 'Dashboard overview'
                                    : 'Dashboard overview')
                                : 'GainPath, Kulim',
                            style: AdminPageHeadingStyle.title(context),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            widget.live
                                ? (widget.liveSession != null
                                    ? 'Connected as ${widget.liveSession!.displayName ?? widget.liveSession!.email}'
                                    : 'Live platform administration.')
                                : 'Here is how the platform is doing.',
                            style: Theme.of(context).textTheme.bodyLarge,
                          ),
                        ],
                      ),
                    ),
                    PopupMenuButton<String>(
                      offset: const Offset(0, 42),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                      onSelected: _onRangeSelected,
                      itemBuilder: (context) => _ranges
                          .map((r) => PopupMenuItem(value: r, child: Text(r)))
                          .toList(),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.hairline),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.calendar_today_rounded,
                                size: 15, color: AppColors.inkSoft),
                            const SizedBox(width: 8),
                            Text(_range,
                                style: const TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w600)),
                            const SizedBox(width: 6),
                            const Icon(Icons.expand_more_rounded,
                                size: 17, color: AppColors.inkSoft),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                if (snapshot?.operations != null)
                  OriginalReportContext(snapshot: snapshot!),
                Wrap(
                  spacing: 16,
                  runSpacing: 16,
                  children: _getKpis(snapshot)
                      .map((s) => _KpiCard(
                          label: s[0],
                          value: s[1],
                          delta: s[2],
                          width: constraints.maxWidth >= 1100
                              ? (constraints.maxWidth - 104) / 4
                              : constraints.maxWidth >= 650
                                  ? (constraints.maxWidth - 72) / 2
                                  : constraints.maxWidth - 56))
                      .toList(),
                ),
                const SizedBox(height: 24),
                if (snapshot?.unified != null)
                  UnifiedBusinessSection(snapshot: snapshot!),
                wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                              flex: 2, child: _leftColumn(context, snapshot)),
                          const SizedBox(width: 20),
                          Expanded(
                              flex: 1,
                              child: _rightColumn(context, snapshot: snapshot)),
                        ],
                      )
                    : Column(
                        children: [
                          _leftColumn(context, snapshot),
                          const SizedBox(height: 20),
                          _rightColumn(context, snapshot: snapshot),
                        ],
                      ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _leftColumn(BuildContext context, AdminReportingSnapshot? snapshot) {
    final hourlySessions = _getHourlySessions(snapshot);
    final trend = _getRevenueTrend(snapshot);
    final totalRev = snapshot?.totalRevenue;
    final displayRevenue = widget.live
        ? (totalRev != null
            ? '${totalRev.currency} ${(totalRev.minorUnits / 100).toStringAsFixed(2)}'
            : 'RM —')
        : 'RM ${_revenueTrend.last}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Eyebrow(_operational
            ? 'Bookings created by day'
            : 'Sessions today, by hour'),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(alignment: Alignment.center, children: [
                if (_operational)
                  OriginalBookingBars(days: snapshot?.operations?.daily ?? [])
                else
                  BarChart(hourlySessions,
                      height: 150,
                      seriesLabel: 'Sessions',
                      unit: 'sessions',
                      labels: widget.live
                          ? snapshot?.hourlySessions
                              ?.map((p) => p.label)
                              .toList()
                          : null),
                if (widget.live &&
                    (_operational
                        ? snapshot?.operations?.daily.isEmpty ?? true
                        : hourlySessions.isEmpty))
                  Text(snapshot == null
                      ? 'Booking data unavailable'
                      : 'No bookings recorded in this period')
              ]),
              const SizedBox(height: 10),
              Text(
                widget.live
                    ? (_operational && snapshot?.operations != null
                        ? '${snapshot!.totalBookingsCount} bookings created · ${snapshot.operations!.scheduledStarts} confirmed/completed scheduled starts in this period.'
                        : hourlySessions.isNotEmpty
                            ? 'Tracked session volume for this reporting window.'
                            : 'Hourly session metrics are unavailable in this environment.')
                    : 'Peak demand sits between 5pm and 8pm on weekdays.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Eyebrow(_operational ? 'Cleared collections' : 'Revenue trend'),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    displayRevenue,
                    style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: _DeltaTag(
                          delta: widget.live ? '—' : '+5% vs last month',
                          positive: !widget.live,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (snapshot?.operations != null)
                OriginalReceiptTrend(snapshot: snapshot!)
              else
                Stack(alignment: Alignment.center, children: [
                  TrendChart.data([
                    for (var i = 0; i < trend.length; i++)
                      ChartDatum(
                          categoryLabel: widget.live &&
                                  i < (snapshot?.revenueTrend?.length ?? 0)
                              ? snapshot!.revenueTrend![i].label
                              : 'Observation ${i + 1}',
                          seriesLabel: 'Revenue',
                          value: trend[i],
                          unit: 'MYR',
                          decimalPlaces: 2)
                  ]),
                  if (widget.live && trend.isEmpty) Text('—')
                ]),
              if (widget.live && !_operational) ...[
                const SizedBox(height: 10),
                Text(
                  trend.isNotEmpty
                      ? 'Aggregate revenue for this reporting window.'
                      : 'Revenue tracking is unavailable in this environment.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
              if (snapshot?.operations != null) ...[
                const SizedBox(height: 16),
                OriginalReceiptBreakdown(snapshot: snapshot!),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (_operational && _reportingCubit != null)
          AdminWorkoutAnalytics(
              query: _reportingCubit!.state.query, compact: true),
        const Eyebrow('Recent activity'),
        Panel(
          padding: EdgeInsets.zero,
          child: (widget.live &&
                  (snapshot?.recentActivity == null ||
                      snapshot!.recentActivity!.isEmpty))
              ? Padding(
                  padding: EdgeInsets.symmetric(vertical: 36, horizontal: 20),
                  child: Center(
                    child: Text(
                      _operational
                          ? 'Individual activity feed is unavailable. This report contains aggregates only.'
                          : 'No recent activity recorded for this period.',
                      style: const TextStyle(color: AppColors.inkSoft),
                    ),
                  ),
                )
              : Column(
                  children: List.generate(
                      widget.live && snapshot?.recentActivity != null
                          ? snapshot!.recentActivity!.length
                          : _activity.length, (i) {
                    final item = widget.live && snapshot?.recentActivity != null
                        ? snapshot!.recentActivity![i]
                        : null;
                    final title = item?.title ?? _activity[i][0] as String;
                    final subtitle =
                        item?.subtitle ?? _activity[i][1] as String;
                    final icon = item?.icon ?? _activity[i][2] as IconData;
                    final color = item?.color ?? _activity[i][3] as Color;
                    return Column(
                      children: [
                        if (i > 0) const Divider(height: 1, indent: 62),
                        ListTile(
                          leading: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: Icon(icon, size: 18, color: color),
                          ),
                          title: Text(title,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.ink,
                                  )),
                          trailing: Text(subtitle,
                              style: const TextStyle(
                                  fontSize: 11.5, color: AppColors.inkSoft)),
                        ),
                      ],
                    );
                  }),
                ),
        ),
      ],
    );
  }

  Widget _rightColumn(BuildContext context,
      {AdminReportingSnapshot? snapshot}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Eyebrow('Needs attention'),
        Panel(
          padding: EdgeInsets.zero,
          child: widget.live
              ? Column(
                  children: [
                    _alert(
                      context,
                      Icons.workspace_premium_rounded,
                      AppColors.warning,
                      'Coach verification',
                      'Review pending coach applications and certificates',
                      onTap: widget.onOpenCoaches,
                    ),
                    const Divider(height: 1, indent: 62),
                    _alert(
                      context,
                      Icons.receipt_long_rounded,
                      AppColors.inkSoft,
                      'Refund requests',
                      'Review booking payments, bill recovery and refund requests',
                      onTap: widget.onOpenRefunds,
                    ),
                    const Divider(height: 1, indent: 62),
                    _alert(
                      context,
                      Icons.warning_amber_rounded,
                      AppColors.inkSoft,
                      'Risk monitoring',
                      'Posture score risk detection is unavailable in this release',
                    ),
                  ],
                )
              : Column(
                  children: [
                    _alert(
                        context,
                        Icons.workspace_premium_rounded,
                        AppColors.warning,
                        '1 coach awaiting verification',
                        'Hafiz Aziz uploaded a certificate 2 days ago'),
                    const Divider(height: 1, indent: 62),
                    _alert(
                        context,
                        Icons.receipt_long_rounded,
                        AppColors.danger,
                        '2 refund requests pending',
                        'Oldest submitted 3 days ago',
                        onTap: widget.onOpenRefunds),
                    const Divider(height: 1, indent: 62),
                    _alert(
                        context,
                        Icons.warning_amber_rounded,
                        AppColors.warning,
                        '3 members flagged at risk',
                        'Low form scores across recent sessions'),
                  ],
                ),
        ),
        const SizedBox(height: 20),
        const Eyebrow('Quick actions'),
        if (snapshot?.operations != null) ...[
          Panel(
              child: Row(children: [
            const Icon(Icons.people_alt_outlined, color: AppColors.primary),
            const SizedBox(width: 12),
            Expanded(
                child: Text('Current active Coach accounts',
                    style: Theme.of(context).textTheme.bodyMedium)),
            const SizedBox(width: 8),
            Text('${snapshot!.activeCoachesCount}',
                style: Theme.of(context).textTheme.titleLarge),
          ])),
          const SizedBox(height: 12),
        ],
        Panel(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              _action(
                context,
                Icons.qr_code_scanner_rounded,
                'Process a voucher',
                widget.live
                    ? 'Verify and collect an existing reward voucher'
                    : 'Redeem a member reward at the desk',
                () {
                  if (widget.live) {
                    widget.onProcessVoucher?.call();
                  } else {
                    Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const ProcessVoucherScreen()));
                  }
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.surface,
            border: Border.all(color: AppColors.hairline),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.groups_rounded,
                  color: AppColors.inkSoft, size: 20),
              const SizedBox(height: 12),
              Text(
                widget.live
                    ? 'Connected Organization'
                    : '9 coaches, 284 members',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: AppColors.ink, fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 4),
              Text(
                widget.live
                    ? (widget.liveSession != null
                        ? 'Connected as ${widget.liveSession!.displayName ?? widget.liveSession!.email} (${widget.liveSession!.organizationId}). Administrator access is active.'
                        : 'Organization administration is connected.')
                    : 'Facility is trending 12% above last month\'s active member count.',
                style: TextStyle(
                    fontSize: 12.5, color: AppColors.inkSoft, height: 1.4),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _alert(BuildContext context, IconData icon, Color color, String title,
      String subtitle,
      {VoidCallback? onTap}) {
    return ListTile(
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: color == AppColors.danger
              ? AppColors.dangerTint
              : AppColors.accentTint,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Icon(icon, size: 20, color: color),
      ),
      title: Text(title, style: Theme.of(context).textTheme.titleMedium),
      subtitle: Text(subtitle,
          style:
              Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 13)),
      trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
      onTap: onTap ?? () => showToast(context, 'Opening item.'),
    );
  }

  Widget _action(BuildContext context, IconData icon, String title,
      String subtitle, VoidCallback onTap) {
    return ListTile(
      onTap: onTap,
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
            color: AppColors.primaryTint,
            borderRadius: BorderRadius.circular(11)),
        child: Icon(icon, size: 20, color: AppColors.primary),
      ),
      title: Text(title, style: Theme.of(context).textTheme.titleMedium),
      subtitle: Text(subtitle,
          style:
              Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 13)),
      trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
    );
  }
}

class _KpiCard extends StatelessWidget {
  final String label;
  final String value;
  final String delta;
  final double width;
  const _KpiCard(
      {required this.label,
      required this.value,
      required this.delta,
      this.width = 258});

  bool get _positive => delta.trim().startsWith('+');

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 8),
            Text(value,
                style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink)),
            if (delta.trim().isNotEmpty &&
                delta.trim() != '—' &&
                delta.trim() != '-') ...[
              const SizedBox(height: 8),
              _DeltaTag(delta: delta, positive: _positive),
            ],
          ],
        ),
      ),
    );
  }
}

class _DeltaTag extends StatelessWidget {
  final String delta;
  final bool positive;
  const _DeltaTag({required this.delta, required this.positive});

  @override
  Widget build(BuildContext context) {
    final color = positive ? AppColors.success : AppColors.inkSoft;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: positive ? AppColors.successTint : AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (positive)
            const Icon(Icons.arrow_upward_rounded,
                size: 12, color: AppColors.success),
          if (positive) const SizedBox(width: 3),
          Flexible(
            child: Text(delta,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 11.5, fontWeight: FontWeight.w700, color: color)),
          ),
        ],
      ),
    );
  }
}

/// AD-M11.5 — Process Reward Redemption Voucher.
class ProcessVoucherScreen extends StatefulWidget {
  const ProcessVoucherScreen({super.key});

  @override
  State<ProcessVoucherScreen> createState() => _ProcessVoucherScreenState();
}

class _ProcessVoucherScreenState extends State<ProcessVoucherScreen> {
  final _code = TextEditingController();
  bool _found = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Process voucher')),
      body: PageBody(
        children: [
          Text('Enter or scan the code the member is showing you.',
              style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 18),
          TextField(
            controller: _code,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(
              labelText: 'Voucher code',
              hintText: 'GP-XXXX-XXXX',
              suffixIcon: IconButton(
                icon: const Icon(Icons.qr_code_scanner_rounded),
                onPressed: () {
                  _code.text = 'GP-4K7M-92XA';
                  setState(() => _found = true);
                },
              ),
            ),
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: () {
              if (_code.text.trim().isEmpty) {
                showToast(context, 'Enter a code first.');
                return;
              }
              setState(() => _found = true);
            },
            child: Text('Look up code'),
          ),
          if (_found) ...[
            const SizedBox(height: 24),
            Panel(
              background: AppColors.primaryTint,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.check_circle_rounded,
                          color: AppColors.success),
                      const SizedBox(width: 10),
                      Text('Valid voucher',
                          style: Theme.of(context).textTheme.titleMedium),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const DetailRow('Member', 'ZhengYang'),
                  const Divider(height: 18),
                  const DetailRow('Reward', 'Protein Shake Voucher'),
                  const Divider(height: 18),
                  const DetailRow('Points used', '400'),
                  const Divider(height: 18),
                  const DetailRow('Issued', '2 days ago'),
                ],
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () {
                Navigator.pop(context);
                showToast(context, 'Voucher redeemed. Hand over the reward.');
              },
              child: Text('Confirm and hand over reward'),
            ),
          ],
        ],
      ),
    );
  }
}
