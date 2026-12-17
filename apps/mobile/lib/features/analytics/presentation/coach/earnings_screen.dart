import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_domain/analytics.dart';
import '../../domain/coach_statement_print.dart';
import 'package:gainpath_domain/identity.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import 'package:syncfusion_flutter_charts/charts.dart';

part 'earnings_dashboard_data.dart';
part 'earnings_dashboard_widgets.dart';

class EarningsScreen extends StatefulWidget {
  const EarningsScreen({
    super.key,
    this.connected = false,
    this.report,
    this.exportPdf,
    this.exportReportPdf,
    this.isCurrent,
    this.bookings,
    this.rating,
    this.reviews,
    this.reviewReport,
    this.reviewsUnavailable = false,
    this.onViewEarnings,
    this.onViewReviews,
    this.onViewRecentSessions,
    this.onViewPeriod,
    this.onViewClient,
    this.onOpenSession,
    this.onRefresh,
  });

  final bool connected;
  final CoachReport? report;
  final Future<bool> Function(List<String>)? exportPdf;
  final Future<bool> Function(ReportPrintDocument)? exportReportPdf;
  final bool Function()? isCurrent;
  final List<Booking>? bookings;
  final double? rating;
  final int? reviews;
  final CoachReviewReport? reviewReport;
  final bool reviewsUnavailable;
  final VoidCallback? onViewEarnings;
  final VoidCallback? onViewReviews;
  final VoidCallback? onViewRecentSessions;
  final void Function(String firstDate, String throughDate)? onViewPeriod;
  final void Function(String memberId, String memberName)? onViewClient;
  final void Function(String bookingId)? onOpenSession;
  final Future<void> Function()? onRefresh;

  @override
  State<EarningsScreen> createState() => _EarningsScreenState();
}

class _EarningsScreenState extends State<EarningsScreen> {
  _PeriodGrouping _grouping = _PeriodGrouping.week;
  String? _periodId;
  bool _exporting = false;

  Future<void> _exportStatement(
    List<CoachReportSession> completed,
    DateTime first,
    DateTime last,
    int totalMinor,
    double? rating,
    int? reviewCount,
  ) async {
    final exportPdf = widget.exportPdf;
    final exportReportPdf = widget.exportReportPdf;
    if (_exporting ||
        exportPdf == null && exportReportPdf == null ||
        widget.isCurrent?.call() == false) {
      return;
    }
    final report = widget.report;
    final printDocument = report == null
        ? null
        : buildCoachStatementPrint(report, generatedAt: DateTime.now().toUtc());
    final lines = <String>[
      'GainPath Coach Earnings Statement',
      'Period: ${_isoDate(first)} to ${_isoDate(last)} (Malaysia time)',
      'Completed sessions: ${completed.length}',
      if (report != null) ...[
        'Eligible session revenue: ${_money(report.grossMinor)}',
        'Platform share: ${_money(report.platformMinor)}',
      ],
      'Coach earnings: ${_money(totalMinor)}',
      if (report != null && report.reversedMinor > 0)
        'Reversed earnings: ${_money(report.reversedMinor)}',
      if (reviewCount != null)
        'Member reviews: $reviewCount${rating == null ? '' : ' | Average rating: ${rating.toStringAsFixed(1)}/5'}',
      '',
      'Completed sessions | Date | Booking ID | Member | Coach earnings | Status',
      for (final session in completed)
        '${_isoDate(_sessionDay(session.booking))} | '
            '${session.booking.id} | ${_memberName(session.booking)} | '
            '${session.eligible ? _money(session.coachMinor) : '—'} | '
            '${session.earningState.label}',
    ];
    setState(() => _exporting = true);
    try {
      final saved = exportReportPdf != null && printDocument != null
          ? await exportReportPdf(printDocument)
          : await exportPdf!(lines);
      if (mounted && widget.isCurrent?.call() != false && saved) {
        showToast(context, 'Statement PDF saved.');
      }
    } catch (_) {
      if (mounted && widget.isCurrent?.call() != false) {
        showToast(context, 'Statement could not be saved. Please retry.');
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  List<CoachReportSession> _sessions() {
    final report = widget.report;
    if (report != null) return report.sessions;

    final bookings = widget.bookings ??
        (widget.connected
            ? const <Booking>[]
            : context.watch<BookingRepository>().coachRoster);
    return bookings.map((booking) {
      final eligible =
          !widget.connected && booking.status == BookingStatus.completed;
      final minor = (booking.fee * 100).round();
      return CoachReportSession(
        booking: booking,
        grossMinor: eligible ? minor : 0,
        coachMinor: eligible ? minor : 0,
        platformMinor: 0,
        reversedMinor: 0,
        eligible: eligible,
        sessionAmountMinor: minor,
      );
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final coach =
        widget.connected ? null : context.watch<CoachRepository>().currentCoach;
    final reviewReport = widget.reviewReport;
    final rating = widget.reviewsUnavailable
        ? null
        : reviewReport != null
            ? reviewReport.averageRating
            : widget.rating ?? coach?.rating;
    final reviews = widget.reviewsUnavailable
        ? null
        : reviewReport?.reviewCount ??
            widget.reviews ??
            report?.reviewCount ??
            coach?.reviews;

    final malaysiaNow =
        coachMalaysiaTime(DateTime.now().millisecondsSinceEpoch);
    final today =
        DateTime.utc(malaysiaNow.year, malaysiaNow.month, malaysiaNow.day);
    final first = DateTime.tryParse('${report?.firstDate}T00:00:00Z') ??
        today.subtract(const Duration(days: 30));
    final last = DateTime.tryParse('${report?.throughDate}T00:00:00Z') ?? today;
    final available = report != null || !widget.connected;

    final sessions = _sessions().where((session) {
      final date = _sessionDay(session.booking);
      return !date.isBefore(first) && !date.isAfter(last);
    }).toList()
      ..sort((a, b) => b.booking.start.compareTo(a.booking.start));
    final completed = sessions.where((session) {
      return (session.rawStatus ?? session.booking.status.name) == 'completed';
    }).toList();
    final eligible = completed.where((session) => session.eligible).toList();
    final totalMinor = report?.coachMinor ??
        eligible.fold<int>(0, (total, session) => total + session.coachMinor);
    final weeks = available
        ? _periods(first, last, eligible, _PeriodGrouping.week)
        : <_EarningsPeriod>[];
    final periods = _grouping == _PeriodGrouping.week || !available
        ? weeks
        : _periods(first, last, eligible, _PeriodGrouping.month);
    final selected =
        periods.where((period) => period.id == _periodId).firstOrNull ??
            periods.lastOrNull;
    final bestWeek = weeks
        .where((period) => period.eligibleCount > 0)
        .fold<_EarningsPeriod?>(null, (best, week) {
      return best == null || week.totalMinor >= best.totalMinor ? week : best;
    });
    final clients = _topClients(completed);
    final retention = _BookingRetention(sessions);
    final canExport = available &&
        completed.isNotEmpty &&
        (widget.exportPdf != null ||
            report != null && widget.exportReportPdf != null);

    final body = PageBody(
      physics: widget.onRefresh == null
          ? null
          : const AlwaysScrollableScrollPhysics(),
      children: [
        _EarningsHero(
          total: available ? _money(totalMinor) : '—',
          period: available ? _dateRange(first, last) : 'Earnings unavailable',
          onViewEarnings: widget.onViewEarnings,
        ),
        const SizedBox(height: 12),
        _ReviewSummary(
          rating: rating,
          reviewCount: reviews,
          onTap: widget.onViewReviews,
        ),
        const SizedBox(height: 20),
        const Eyebrow('Performance'),
        _RetentionPanel(retention: available ? retention : null),
        const SizedBox(height: 10),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _MetricTile(
                  title: 'Avg / Session',
                  value: available && eligible.isNotEmpty
                      ? _money(totalMinor / eligible.length)
                      : '—',
                  detail: available && eligible.isNotEmpty
                      ? _count(eligible.length, 'session')
                      : null,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MetricTile(
                  title: 'Best Week',
                  value: available ? _money(bestWeek?.totalMinor ?? 0) : '—',
                  detail: bestWeek?.label,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        const Eyebrow('Earnings over time'),
        if (selected == null)
          const Panel(child: Text('Earnings are currently unavailable.'))
        else
          _EarningsTrend(
            periods: periods,
            selected: selected,
            grouping: _grouping,
            onChangeGrouping: (grouping) => setState(() {
              _grouping = grouping;
              _periodId = null;
            }),
            onSelect: (period) => setState(() => _periodId = period.id),
            onViewPeriod: widget.onViewPeriod,
          ),
        const SizedBox(height: 24),
        const Eyebrow('Top clients'),
        if (clients.isEmpty)
          Panel(
            child: Text(available
                ? 'No client earnings to show for this period.'
                : 'Client earnings are currently unavailable.'),
          )
        else
          _SummaryRows(children: [
            for (final client in clients.take(3))
              _SummaryRow(
                icon: Icons.person_outline_rounded,
                title: client.name,
                description: _count(client.completedCount, 'completed session'),
                amount: _money(client.earnedMinor),
                onTap: widget.onViewClient == null
                    ? null
                    : () => widget.onViewClient!(client.id, client.name),
              ),
          ]),
        const SizedBox(height: 24),
        _RecentSessionsHeading(onViewAll: widget.onViewRecentSessions),
        if (completed.isEmpty)
          Panel(
            child: Text(available || widget.bookings != null
                ? 'No completed sessions in this period.'
                : 'Recent sessions are currently unavailable.'),
          )
        else
          _SummaryRows(children: [
            for (final session in completed.take(4))
              _SummaryRow(
                icon: Icons.event_available_outlined,
                title: _memberName(session.booking),
                description:
                    '${_shortDate(_sessionDay(session.booking))} · ${session.serviceName}',
                status: session.eligible
                    ? 'Completed'
                    : 'Completed · ${session.earningState.label}',
                amount: session.eligible
                    ? _money(session.coachMinor)
                    : session.sessionAmountMinor == null
                        ? null
                        : _money(session.sessionAmountMinor!),
                amountLabel:
                    session.eligible ? 'Coach earnings' : 'Session fee',
                onTap: widget.onOpenSession == null
                    ? null
                    : () => widget.onOpenSession!(session.booking.id),
              ),
          ]),
      ],
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Earnings'),
        actions: [
          IconButton(
            icon: const Icon(Icons.ios_share_rounded),
            tooltip: _exporting ? 'Saving statement' : 'Export statement',
            onPressed: !canExport || _exporting
                ? null
                : () => _exportStatement(
                    completed, first, last, totalMinor, rating, reviews),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: widget.onRefresh == null
              ? body
              : RefreshIndicator(onRefresh: widget.onRefresh!, child: body),
        ),
      ),
    );
  }
}
