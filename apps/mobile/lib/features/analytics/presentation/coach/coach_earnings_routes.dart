import 'package:flutter/material.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_domain/gainpath_domain.dart'
    show BookingCursor, PersistedBookingRecord;
import 'package:gainpath_ui/gainpath_ui.dart';
import 'package:intl/intl.dart';

part 'coach_earning_detail_screen.dart';
part 'coach_reviews_screen.dart';

enum _HistoryRange {
  week('This Week'),
  month('This Month'),
  all('All Time'),
  custom('Custom');

  const _HistoryRange(this.label);
  final String label;
}

class CoachEarningsHistoryScreen extends StatefulWidget {
  const CoachEarningsHistoryScreen({
    super.key,
    required this.repository,
    required this.isCurrent,
    required this.onOpenSession,
    this.firstDate,
    this.throughDate,
    this.memberId,
    this.memberName,
    this.todayLocalDate,
  });

  final CoachEarningsRepository repository;
  final bool Function() isCurrent;
  final void Function(PersistedBookingRecord) onOpenSession;
  final String? firstDate, throughDate, memberId, memberName, todayLocalDate;

  @override
  State<CoachEarningsHistoryScreen> createState() =>
      _CoachEarningsHistoryScreenState();
}

class _CoachEarningsHistoryScreenState
    extends State<CoachEarningsHistoryScreen> {
  final _records = <String, CoachReportSession>{};
  final _seenCursors = <(int, String)>{};
  late _HistoryRange _range;
  late String _today;
  String? _firstDate, _throughDate;
  CoachEarningState? _earningState;
  BookingCursor? _cursor;
  bool _newestFirst = true, _loading = true, _loadingMore = false;
  bool _failed = false, _pageFailed = false;
  int _request = 0;

  bool get _active => mounted && widget.isCurrent();

  @override
  void initState() {
    super.initState();
    _resetRange();
    _load();
  }

  @override
  void didUpdateWidget(covariant CoachEarningsHistoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository ||
        oldWidget.memberId != widget.memberId ||
        oldWidget.firstDate != widget.firstDate ||
        oldWidget.throughDate != widget.throughDate) {
      _resetRange();
      _load();
    }
  }

  void _resetRange() {
    _today = widget.todayLocalDate ??
        coachMalaysiaDate(DateTime.now().millisecondsSinceEpoch);
    _firstDate = widget.firstDate;
    _throughDate = widget.throughDate;
    _range = _firstDate == null && _throughDate == null
        ? _HistoryRange.all
        : _HistoryRange.custom;
  }

  Future<void> _load({bool more = false}) async {
    if (!_active || (more && (_cursor == null || _loadingMore || _loading))) {
      return;
    }
    final request = ++_request;
    final cursor = more ? _cursor : null;
    setState(() {
      if (more) {
        _loadingMore = true;
        _pageFailed = false;
      } else {
        _cursor = null;
        _records.clear();
        _seenCursors.clear();
        _loading = true;
        _loadingMore = false;
        _failed = false;
        _pageFailed = false;
      }
    });

    try {
      final page = await widget.repository.loadEarningsHistory(
        firstDate: _firstDate,
        throughDate: _throughDate,
        state: _earningState,
        memberId: widget.memberId,
        cursor: cursor,
        newestFirst: _newestFirst,
      );
      if (!_active || request != _request) return;
      final next = page.nextCursor;
      if (next != null &&
          !_seenCursors.add((next.startAtMillis, next.bookingId))) {
        throw StateError('Repeated earnings history cursor');
      }
      setState(() {
        _today = page.todayLocalDate;
        for (final session in page.records) {
          _records[session.booking.id] = session;
        }
        _cursor = next;
        _loading = false;
        _loadingMore = false;
      });
    } catch (_) {
      if (!_active || request != _request) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _failed = !more;
        _pageFailed = more;
      });
    }
  }

  Future<void> _selectRange(_HistoryRange range) async {
    if (!_active) return;
    final today = DateTime.parse(_today);
    if (range == _HistoryRange.custom) {
      DateTime? first = _firstDate == null ? null : DateTime.parse(_firstDate!);
      DateTime? last =
          _throughDate == null ? null : DateTime.parse(_throughDate!);
      final minimum = DateTime(2000);
      if (first != null && first.isBefore(minimum)) first = minimum;
      if (last != null && last.isAfter(today)) last = today;
      final selected = await showDateRangePicker(
        context: context,
        firstDate: minimum,
        lastDate: today,
        currentDate: today,
        initialDateRange: first != null &&
                last != null &&
                !first.isAfter(last) &&
                !last.isBefore(minimum)
            ? DateTimeRange(start: first, end: last)
            : null,
      );
      if (!_active || selected == null) return;
      _firstDate = _isoDate.format(selected.start);
      _throughDate = _isoDate.format(selected.end);
    } else {
      final first = switch (range) {
        _HistoryRange.week =>
          DateTime.utc(today.year, today.month, today.day - today.weekday + 1),
        _HistoryRange.month => DateTime.utc(today.year, today.month),
        _ => null,
      };
      _firstDate = first == null ? null : _isoDate.format(first);
      _throughDate = first == null ? null : _today;
    }
    _range = range;
    await _load();
  }

  void _openDetail(String bookingId) {
    if (!_active) return;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CoachEarningDetailScreen(
        repository: widget.repository,
        isCurrent: widget.isCurrent,
        bookingId: bookingId,
        onOpenSession: widget.onOpenSession,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.memberId == null
        ? 'Earnings history'
        : 'Client earnings history';
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: !widget.isCurrent()
          ? const SizedBox.shrink()
          : _ReportList(
              onRefresh: () => _load(),
              children: [
                if (widget.memberName case final name?)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(name,
                        style: Theme.of(context).textTheme.titleLarge),
                  ),
                _buildTopFilterSection(context),
                if (_loading)
                  const _ReportLoading(label: 'Loading earnings history')
                else if (_failed)
                  _ReportNotice(
                    icon: Icons.cloud_off_outlined,
                    message: 'Couldn’t load earnings history.',
                    onRetry: () => _load(),
                  )
                else if (_records.isEmpty)
                  const _ReportNotice(
                    icon: Icons.receipt_long_outlined,
                    message: 'No sessions match these filters.',
                  )
                else
                  for (final session in _records.values)
                    _EarningHistoryCard(
                      session: session,
                      onTap: () => _openDetail(session.booking.id),
                    ),
                if (_loadingMore)
                  const _ReportLoading(label: 'Loading more sessions')
                else if (_pageFailed)
                  _ReportNotice(
                    icon: Icons.cloud_off_outlined,
                    message: 'Couldn’t load more sessions.',
                    onRetry: () => _load(more: true),
                  )
                else if (_cursor != null)
                  Center(
                    child: OutlinedButton(
                      onPressed: () => _load(more: true),
                      child: const Text('Load more'),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _buildTopFilterSection(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairline),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Range pills in a horizontally scrollable row to prevent awkward multi-line reflow
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final range in _HistoryRange.values) ...[
                  ChoiceChip(
                    label: Text(range.label),
                    selected: _range == range,
                    onSelected: (_) => _selectRange(range),
                    showCheckmark: false,
                    selectedColor: AppColors.primary,
                    backgroundColor: AppColors.surfaceAlt,
                    labelStyle: TextStyle(
                      color: _range == range ? Colors.white : AppColors.inkSoft,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: BorderSide(
                        color: _range == range
                            ? AppColors.primary
                            : AppColors.hairline,
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  if (range != _HistoryRange.values.last)
                    const SizedBox(width: 8),
                ],
              ],
            ),
          ),

          // Custom Date Range banner if active
          if (_range == _HistoryRange.custom &&
              (_firstDate != null || _throughDate != null))
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: InkWell(
                onTap: () => _selectRange(_HistoryRange.custom),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.primaryTint,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.date_range_rounded,
                          size: 15, color: AppColors.primary),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          [
                            if (_firstDate case final first?)
                              _dateLabel.format(DateTime.parse(first)),
                            if (_throughDate case final last?)
                              _dateLabel.format(DateTime.parse(last)),
                          ].join(' – '),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primaryDark,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Icon(Icons.edit_calendar_rounded,
                          size: 14, color: AppColors.primary),
                    ],
                  ),
                ),
              ),
            ),

          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Divider(height: 1, color: AppColors.hairline),
          ),

          // Secondary filters: Status and Sort dropdowns
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              PopupMenuButton<int>(
                tooltip: 'Filter by earnings status',
                position: PopupMenuPosition.under,
                itemBuilder: (_) => [
                  const PopupMenuItem(
                      value: -1, child: Text('All statuses')),
                  for (final state in CoachEarningState.values)
                    PopupMenuItem(
                        value: state.index, child: Text(state.label)),
                ],
                onSelected: (state) {
                  _earningState = state < 0
                      ? null
                      : CoachEarningState.values[state];
                  _load();
                },
                child: _FilterLabel(
                  _earningState?.label ?? 'All statuses',
                  icon: Icons.filter_list_rounded,
                  isActive: _earningState != null,
                ),
              ),
              PopupMenuButton<bool>(
                tooltip: 'Sort by session date',
                position: PopupMenuPosition.under,
                itemBuilder: (_) => const [
                  PopupMenuItem(
                      value: true, child: Text('Newest first')),
                  PopupMenuItem(
                      value: false, child: Text('Oldest first')),
                ],
                onSelected: (newestFirst) {
                  _newestFirst = newestFirst;
                  _load();
                },
                child: _FilterLabel(
                  _newestFirst ? 'Newest first' : 'Oldest first',
                  icon: Icons.swap_vert_rounded,
                  isActive: false,
                ),
              ),
              if (_earningState != null)
                InkWell(
                  onTap: () {
                    _earningState = null;
                    _load();
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: const [
                        Icon(Icons.close_rounded,
                            size: 14, color: AppColors.inkSoft),
                        SizedBox(width: 2),
                        Text(
                          'Reset',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.inkSoft,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EarningHistoryCard extends StatelessWidget {
  const _EarningHistoryCard({required this.session, required this.onTap});
  final CoachReportSession session;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final booking = session.booking;
    return _ReportCard(
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        title: Text(booking.memberName),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(session.serviceName),
              Text(_sessionDate(booking.start.millisecondsSinceEpoch)),
              Text('Booking ${booking.id}'),
              if (session.sessionAmountMinor case final amount?)
                Text('Session amount · ${_money(amount)}'),
              const SizedBox(height: 6),
              _EarningsStatus(session.earningState),
              if (session.earningState == CoachEarningState.confirmed)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Coach earnings · ${_money(session.coachMinor)}',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(color: AppColors.primaryDark),
                  ),
                )
              else
                Text('Coach earnings · ${_money(0)}'),
            ],
          ),
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
      ),
    );
  }
}

final _isoDate = DateFormat('yyyy-MM-dd', 'en_US');
final _dateLabel = DateFormat('d MMM yyyy', 'en_US');
final _sessionDateFormat = DateFormat('d MMM yyyy, h:mm a', 'en_US');
final _moneyFormat = NumberFormat.currency(locale: 'en_MY', symbol: 'RM ');

String _sessionDate(int millis) =>
    _sessionDateFormat.format(coachMalaysiaTime(millis));
String _money(int minor) => _moneyFormat.format(minor / 100);
String _day(int millis) => _dateLabel.format(coachMalaysiaTime(millis));

class _EarningsStatus extends StatelessWidget {
  const _EarningsStatus(this.state);
  final CoachEarningState state;

  @override
  Widget build(BuildContext context) {
    final (surface, ink) = switch (state) {
      CoachEarningState.confirmed => (
          AppColors.primaryTint,
          AppColors.primaryDark
        ),
      CoachEarningState.pendingPayment || CoachEarningState.paymentReview => (
          AppColors.accentTint,
          AppColors.accentDark
        ),
      _ => (AppColors.surfaceAlt, AppColors.inkSoft),
    };
    return DecoratedBox(
      decoration:
          BoxDecoration(color: surface, borderRadius: BorderRadius.circular(8)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        child: Text(
          state.label,
          style: TextStyle(color: ink, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

class _FilterLabel extends StatelessWidget {
  const _FilterLabel(
    this.text, {
    this.icon,
    this.isActive = false,
  });

  final String text;
  final IconData? icon;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final bgColor = isActive ? AppColors.primaryTint : AppColors.surface;
    final borderColor =
        isActive ? AppColors.primary : AppColors.hairline;
    final textColor = isActive ? AppColors.primaryDark : AppColors.ink;
    final iconColor = isActive ? AppColors.primary : AppColors.inkSoft;

    return Container(
      constraints: const BoxConstraints(minHeight: 38),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bgColor,
        border: Border.all(color: borderColor, width: isActive ? 1.2 : 1.0),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: iconColor),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                color: textColor,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 4),
          Icon(Icons.expand_more_rounded, size: 18, color: iconColor),
        ],
      ),
    );
  }
}

class _ReportList extends StatelessWidget {
  const _ReportList({required this.onRefresh, required this.children});
  final RefreshCallback onRefresh;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: onRefresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: children,
          ),
        ),
      );
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
        color: AppColors.surface,
        margin: const EdgeInsets.only(bottom: 10),
        elevation: 0,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.hairline),
        ),
        child: child,
      );
}

class _ReportLoading extends StatelessWidget {
  const _ReportLoading({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Center(child: CircularProgressIndicator(semanticsLabel: label)),
      );
}

class _ReportNotice extends StatelessWidget {
  const _ReportNotice(
      {required this.icon, required this.message, this.onRetry});
  final IconData icon;
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => _ReportCard(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Icon(icon, color: AppColors.primaryDark),
              const SizedBox(height: 8),
              Text(message, textAlign: TextAlign.center),
              if (onRetry != null)
                TextButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ),
        ),
      );
}
