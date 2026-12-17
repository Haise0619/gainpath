import 'package:flutter/material.dart';
import 'dart:async';
import 'package:gainpath_domain/analytics.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_domain/gainpath_domain.dart'
    show
        SessionScope,
        BookingListRepository,
        PersistedBookingRecord,
        BookingCursor;
import 'package:gainpath_ui/gainpath_ui.dart';

import '../../../coaching/presentation/coach/coach_session_details_screen.dart';
import 'coach_earnings_routes.dart';
import 'earnings_screen.dart';

class LiveCoachEarningsView extends StatefulWidget {
  const LiveCoachEarningsView({
    super.key,
    required this.scope,
    required this.isCurrent,
    required this.coachId,
    required this.bookingListRepo,
    required this.bookingMapper,
    this.performance,
    this.exportPdf,
    this.exportReportPdf,
    this.cancelExport,
    this.sessionDetailsBuilder,
  });

  final SessionScope scope;
  final Module9Repository? performance;
  final Future<bool> Function(List<String>)? exportPdf;
  final Future<bool> Function(ReportPrintDocument)? exportReportPdf;
  final Future<void> Function()? cancelExport;
  final bool Function() isCurrent;
  final String coachId;
  final BookingListRepository bookingListRepo;
  final Booking Function(PersistedBookingRecord) bookingMapper;
  final Widget Function(BuildContext, PersistedBookingRecord)?
      sessionDetailsBuilder;

  @override
  State<LiveCoachEarningsView> createState() => _LiveCoachEarningsViewState();
}

class _LiveCoachEarningsViewState extends State<LiveCoachEarningsView> {
  bool _loading = true;
  bool _loadFailed = false;
  bool _reviewsUnavailable = false;
  List<Booking>? _bookings;
  CoachReport? _report;
  CoachReviewReport? _reviews;
  int _generation = 0;

  CoachEarningsRepository? get _earnings {
    final repository = widget.performance;
    return repository is CoachEarningsRepository
        ? repository as CoachEarningsRepository
        : null;
  }

  bool get _current => mounted && widget.isCurrent();

  @override
  void dispose() {
    unawaited(widget.cancelExport?.call());
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!_current) return;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _loadFailed = false;
    });

    final earnings = _earnings;
    final reviews = earnings == null ? null : _loadReviews(earnings);
    try {
      final report = await widget.performance?.loadPerformance();
      final bookings = report == null
          ? await _loadBookings()
          : report.sessions.map((session) => session.booking).toList();
      if (!_current || generation != _generation) return;
      setState(() {
        _report = report;
        _bookings = bookings;
        _loading = false;
        _reviewsUnavailable = earnings != null && _reviews == null;
      });
      if (reviews != null) {
        final result = await reviews;
        if (!_current || generation != _generation) return;
        setState(() {
          _reviews = result;
          _reviewsUnavailable = result == null;
        });
      }
    } catch (_) {
      if (!_current || generation != _generation) return;
      setState(() {
        _loadFailed = true;
        _loading = false;
      });
      if (_bookings != null) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
            content:
                Text('Couldn’t refresh performance. Pull down to retry.')));
      }
    }
  }

  Future<CoachReviewReport?> _loadReviews(
      CoachEarningsRepository source) async {
    try {
      return await source.loadCoachReviews();
    } catch (_) {
      return null;
    }
  }

  Future<List<Booking>> _loadBookings() async {
    final date = coachMalaysiaTime(DateTime.now().millisecondsSinceEpoch)
        .subtract(const Duration(days: 30))
        .toIso8601String()
        .substring(0, 10);
    final bookings = <Booking>[];
    final seen = <String>{};
    BookingCursor? cursor;
    do {
      final page = await widget.bookingListRepo
          .load(coachId: widget.coachId, firstLocalDate: date, cursor: cursor);
      if (!_current) return const [];
      bookings.addAll(page.records.map(widget.bookingMapper));
      cursor = page.nextCursor;
      if (cursor != null &&
          !seen.add('${cursor.startAtMillis}:${cursor.bookingId}')) {
        throw StateError('Booking pagination did not advance.');
      }
    } while (cursor != null);
    return bookings;
  }

  void _viewHistory({
    String? firstDate,
    String? throughDate,
    String? memberId,
    String? memberName,
  }) {
    final repository = _earnings;
    if (!_current || repository == null) return;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CoachEarningsHistoryScreen(
        repository: repository,
        isCurrent: widget.isCurrent,
        firstDate: firstDate,
        throughDate: throughDate,
        todayLocalDate: _report?.throughDate,
        memberId: memberId,
        memberName: memberName,
        onOpenSession: _openSessionRecord,
      ),
    ));
  }

  void _viewReviews() {
    final repository = _earnings;
    if (!_current || repository == null) return;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CoachReviewsScreen(
        repository: repository,
        isCurrent: widget.isCurrent,
        onOpenSession: _openSession,
      ),
    ));
  }

  Widget _sessionDetails(BuildContext context, PersistedBookingRecord record) =>
      widget.sessionDetailsBuilder?.call(context, record) ??
      CoachSessionDetailsScreen(
          booking: widget.bookingMapper(record), record: record, live: true);

  void _openSessionRecord(PersistedBookingRecord record) {
    if (!_current) return;
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (context) => widget.isCurrent()
            ? _sessionDetails(context, record)
            : const SizedBox.shrink()));
  }

  void _openSession(String bookingId) {
    final repository = _earnings;
    if (!_current || repository == null) return;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => _EarningsSessionLoader(
        load: () => repository.loadEarningDetail(bookingId),
        isCurrent: widget.isCurrent,
        builder: _sessionDetails,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isCurrent()) return const SizedBox.shrink();
    if (_bookings == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Earnings')),
        body: _loading
            ? const Center(
                child: CircularProgressIndicator(
                    semanticsLabel: 'Loading performance'))
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (_loadFailed)
                      _PerformanceFailure(
                        title: 'Couldn’t load performance',
                        onRetry: _load,
                      ),
                  ],
                ),
              ),
      );
    }
    final report = _report;
    final hasEarnings = _earnings != null;
    return EarningsScreen(
      connected: true,
      bookings: _bookings,
      report: report,
      rating: _reviews?.averageRating,
      reviews: _reviews?.reviewCount,
      reviewReport: _reviews,
      reviewsUnavailable: _reviewsUnavailable,
      exportPdf: widget.exportPdf,
      exportReportPdf: widget.exportReportPdf,
      isCurrent: widget.isCurrent,
      onRefresh: _load,
      onViewEarnings: hasEarnings
          ? () => _viewHistory(
              firstDate: report?.firstDate, throughDate: report?.throughDate)
          : null,
      onViewReviews: hasEarnings ? _viewReviews : null,
      onViewPeriod: hasEarnings
          ? (first, through) =>
              _viewHistory(firstDate: first, throughDate: through)
          : null,
      onViewClient: hasEarnings
          ? (id, name) => _viewHistory(memberId: id, memberName: name)
          : null,
      onViewRecentSessions: hasEarnings
          ? () => _viewHistory(
              firstDate: report?.firstDate, throughDate: report?.throughDate)
          : null,
      onOpenSession: hasEarnings ? _openSession : null,
    );
  }
}

class _EarningsSessionLoader extends StatefulWidget {
  const _EarningsSessionLoader({
    required this.load,
    required this.isCurrent,
    required this.builder,
  });

  final Future<CoachEarningDetail> Function() load;
  final bool Function() isCurrent;
  final Widget Function(BuildContext, PersistedBookingRecord) builder;

  @override
  State<_EarningsSessionLoader> createState() => _EarningsSessionLoaderState();
}

class _EarningsSessionLoaderState extends State<_EarningsSessionLoader> {
  late Future<CoachEarningDetail> _detail = widget.load();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<CoachEarningDetail>(
      future: _detail,
      builder: (context, snapshot) {
        if (!widget.isCurrent()) return const SizedBox.shrink();
        if (snapshot.connectionState == ConnectionState.done &&
            snapshot.hasData) {
          return widget.builder(context, snapshot.requireData.bookingRecord);
        }
        return Scaffold(
          appBar: AppBar(title: const Text('Session details')),
          body: snapshot.hasError
              ? ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _PerformanceFailure(
                      title: 'Couldn’t load session details',
                      onRetry: () {
                        final next = widget.load();
                        setState(() {
                          _detail = next;
                        });
                      },
                    ),
                  ],
                )
              : const Center(
                  child: CircularProgressIndicator(
                      semanticsLabel: 'Loading session details')),
        );
      },
    );
  }
}

class _PerformanceFailure extends StatelessWidget {
  const _PerformanceFailure({required this.title, required this.onRetry});

  final String title;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Panel(
        child: Column(
          children: [
            const Icon(Icons.cloud_off_outlined, color: AppColors.primary),
            const SizedBox(height: 8),
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      );
}
