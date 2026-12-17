import 'package:flutter/material.dart';
import '../../application/booking_bloc.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import '../../../../presentation/shared/coach_profile_screen.dart';
import 'message_coach_screen.dart';
import 'reschedule_screen.dart';
import 'widgets/booking_card.dart';
import '../shared/persisted_booking_presentation.dart';
import '../shared/booking_coach_info.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_domain/gainpath_domain.dart'
    show PersistedBookingRecord;
import 'package:gainpath_domain/identity.dart';

const _cancelReasons = [
  'Schedule conflict',
  'Feeling unwell',
  'Found a different time',
  'Other',
];

/// Notification dispatched when a user taps "Find a Coach" in an empty booking state.
class SwitchToFindCoachNotification extends Notification {}

/// AD-M7.3 — View Booking Schedule. Two main tabs — Upcoming and History
/// (with All / Completed / Cancelled sub-filters) — backed by the live
/// `memberBookings` list, so cancelling, rescheduling, or rating here
/// (or from the coach's own profile) is reflected immediately without any
/// local copy to keep in sync.
class BookingScheduleScreen extends StatefulWidget {
  const BookingScheduleScreen(
      {super.key,
      this.persistedBookings,
      this.statusLabels = const {},
      this.details = const {},
      this.onCancelHold,
      this.onReview,
      this.onMessage,
      this.messageIconFor,
      this.onFindCoach,
      this.recordFor,
      this.serverNowMillis,
      this.coachPhotoBuilder,
      this.coachSpecialtyFor,
      this.coachInfoFor,
      this.locationFor,
      this.onPayment,
      this.onNotes,
      this.onRescheduleBooking,
      this.onCancelBooking,
      this.header,
      this.onRefresh,
      this.historyRange,
      this.onRangeChanged,
      this.embedded = false});
  final int? serverNowMillis;
  final Widget? Function(Booking)? coachPhotoBuilder;
  final String? Function(String)? coachSpecialtyFor;
  final Future<BookingCoachInfo>? Function(String)? coachInfoFor;
  final String? Function(Booking)? locationFor;
  final bool embedded;
  final List<Booking>? persistedBookings;
  final Map<String, String> statusLabels;
  final Map<String, Widget> details;
  final void Function(String)? onCancelHold;
  final void Function(String)? onReview;
  final void Function(Booking)? onMessage;
  final Widget? Function(Booking)? messageIconFor;
  final VoidCallback? onFindCoach;
  final PersistedBookingRecord? Function(String id)? recordFor;
  final void Function(String id)? onPayment;
  final void Function(Booking b)? onNotes;
  final void Function(Booking b)? onRescheduleBooking;
  final void Function(Booking, BuildContext)? onCancelBooking;
  final Widget? header;
  final Future<void> Function()? onRefresh;
  final bool? historyRange;
  final void Function(bool showHistory)? onRangeChanged;

  @override
  State<BookingScheduleScreen> createState() => _BookingScheduleScreenState();
}

enum _MainBookingTab { upcoming, history }

enum _HistoryFilter { all, past, completed, cancelled, expired, refunded }

class _BookingScheduleScreenState extends State<BookingScheduleScreen> {
  _MainBookingTab? _userSelectedTab;
  _HistoryFilter _historyFilter = _HistoryFilter.all;

  @override
  void didUpdateWidget(covariant BookingScheduleScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.historyRange != oldWidget.historyRange &&
        widget.historyRange != null) {
      _userSelectedTab = widget.historyRange!
          ? _MainBookingTab.history
          : _MainBookingTab.upcoming;
      _historyFilter = _HistoryFilter.all;
    }
  }

  _MainBookingTab _currentTab(int upcomingCount, int historyCount) {
    if (_userSelectedTab != null) return _userSelectedTab!;
    if (upcomingCount == 0 && historyCount > 0) {
      return _MainBookingTab.history;
    }
    return _MainBookingTab.upcoming;
  }

  void _onFindCoachPressed() {
    if (widget.onFindCoach != null) {
      widget.onFindCoach!();
    } else if (widget.embedded) {
      SwitchToFindCoachNotification().dispatch(context);
    } else {
      Navigator.of(context).maybePop();
    }
  }

  Coach? _coachById(String id) {
    for (final c in context.read<CoachRepository>().coaches) {
      if (c.id == id) return c;
    }
    return null;
  }

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec'
  ];

  String _formatSessionTime(DateTime d) {
    final h = d.hour.toString().padLeft(2, '0');
    final m = d.minute.toString().padLeft(2, '0');
    return '${d.day} ${_months[d.month - 1]}  ·  $h:$m';
  }

  Widget _buildMainTabs(
      _MainBookingTab currentTab, int upcomingCount, int historyCount) {
    return Material(
      type: MaterialType.transparency,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: const BoxDecoration(
          border: Border(
            bottom: BorderSide(color: AppColors.hairline, width: 1),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: _buildMainTabButton(
                tab: _MainBookingTab.upcoming,
                label: 'Upcoming',
                count: upcomingCount,
                isSelected: currentTab == _MainBookingTab.upcoming,
                onTap: () {
                  if (currentTab != _MainBookingTab.upcoming ||
                      widget.historyRange == true) {
                    setState(() => _userSelectedTab = _MainBookingTab.upcoming);
                    widget.onRangeChanged?.call(false);
                  }
                },
              ),
            ),
            Expanded(
              child: _buildMainTabButton(
                tab: _MainBookingTab.history,
                label: 'History',
                count: historyCount,
                isSelected: currentTab == _MainBookingTab.history,
                onTap: () {
                  if (currentTab != _MainBookingTab.history ||
                      widget.historyRange == false) {
                    setState(() {
                      _userSelectedTab = _MainBookingTab.history;
                      _historyFilter = _HistoryFilter.all;
                    });
                    widget.onRangeChanged?.call(true);
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMainTabButton({
    required _MainBookingTab tab,
    required String label,
    required int count,
    required bool isSelected,
    VoidCallback? onTap,
  }) {
    return Semantics(
      selected: isSelected,
      button: true,
      child: InkWell(
        key: ValueKey('tab_${tab.name}'),
        onTap: onTap ??
            () {
              setState(() => _userSelectedTab = tab);
              widget.onRangeChanged?.call(tab == _MainBookingTab.history);
            },
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: isSelected ? AppColors.primary : Colors.transparent,
                width: 2.5,
              ),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected ? AppColors.primary : AppColors.inkSoft,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color:
                      isSelected ? AppColors.primaryTint : AppColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: isSelected ? AppColors.primary : AppColors.inkSoft,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _historyFilterName(_HistoryFilter f) => switch (f) {
        _HistoryFilter.all => 'All records',
        _HistoryFilter.completed => 'Completed',
        _HistoryFilter.cancelled => 'Cancelled',
        _HistoryFilter.past => 'Past sessions',
        _HistoryFilter.expired => 'Expired holds',
        _HistoryFilter.refunded => 'Refunded',
      };

  Widget _buildHistoryFilterBar({
    required int totalCount,
    required int currentCount,
    required int completedCount,
    required int cancelledCount,
    required int pastCount,
    required int expiredCount,
    required int refundedCount,
  }) {
    final hasActiveFilter = _historyFilter != _HistoryFilter.all;
    final activeLabel = _historyFilterName(_historyFilter);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              key: const ValueKey('booking-filter-button'),
              onTap: () => _showFilterBottomSheet(
                totalCount: totalCount,
                completedCount: completedCount,
                cancelledCount: cancelledCount,
                pastCount: pastCount,
                expiredCount: expiredCount,
                refundedCount: refundedCount,
              ),
              borderRadius: BorderRadius.circular(10),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: hasActiveFilter
                      ? AppColors.primary.withValues(alpha: .08)
                      : AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: hasActiveFilter
                        ? AppColors.primary
                        : AppColors.hairline,
                    width: hasActiveFilter ? 1.5 : 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.tune_rounded,
                      size: 16,
                      color: hasActiveFilter
                          ? AppColors.primary
                          : AppColors.inkSoft,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Filter',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight:
                            hasActiveFilter ? FontWeight.w700 : FontWeight.w600,
                        color:
                            hasActiveFilter ? AppColors.primary : AppColors.ink,
                      ),
                    ),
                    if (hasActiveFilter) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          '1',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (hasActiveFilter)
            Container(
              constraints: const BoxConstraints(minHeight: 38),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.surfaceAlt,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.hairline),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      '$activeLabel · $currentCount',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                  GestureDetector(
                    key: const ValueKey('clear-history-filter'),
                    onTap: () =>
                        setState(() => _historyFilter = _HistoryFilter.all),
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: const BoxDecoration(
                        color: AppColors.hairline,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.close_rounded,
                        size: 13,
                        color: AppColors.inkSoft,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                '$totalCount total ${totalCount == 1 ? "record" : "records"}',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.inkSoft,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _showFilterBottomSheet({
    required int totalCount,
    required int completedCount,
    required int cancelledCount,
    required int pastCount,
    required int expiredCount,
    required int refundedCount,
  }) async {
    _HistoryFilter tempFilter = _historyFilter;

    final selected = await showModalBottomSheet<_HistoryFilter>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          Widget optionTile({
            required _HistoryFilter filter,
            required String label,
            required int count,
            required IconData icon,
          }) {
            final isSelected = tempFilter == filter;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                key: ValueKey('filter_${filter.name}'),
                onTap: () => setSheet(() => tempFilter = filter),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? AppColors.primary.withValues(alpha: .08)
                        : AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color:
                          isSelected ? AppColors.primary : AppColors.hairline,
                      width: isSelected ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isSelected
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_off_rounded,
                        size: 20,
                        color:
                            isSelected ? AppColors.primary : AppColors.inkSoft,
                      ),
                      const SizedBox(width: 12),
                      Icon(
                        icon,
                        size: 18,
                        color:
                            isSelected ? AppColors.primary : AppColors.inkSoft,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight:
                                isSelected ? FontWeight.w700 : FontWeight.w500,
                            color:
                                isSelected ? AppColors.primary : AppColors.ink,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? AppColors.primary.withValues(alpha: .15)
                              : AppColors.surfaceAlt,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '$count',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: isSelected
                                ? AppColors.primary
                                : AppColors.inkSoft,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          return SingleChildScrollView(
              child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              20 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: AppColors.hairline,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Filter History',
                          style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                    ),
                    if (tempFilter != _HistoryFilter.all)
                      TextButton(
                        onPressed: () =>
                            setSheet(() => tempFilter = _HistoryFilter.all),
                        child: const Text('Reset'),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  'Select a status to filter your session history',
                  style: TextStyle(fontSize: 12.5, color: AppColors.inkSoft),
                ),
                const SizedBox(height: 16),
                optionTile(
                  filter: _HistoryFilter.all,
                  label: 'All records',
                  count: totalCount,
                  icon: Icons.dashboard_outlined,
                ),
                optionTile(
                  filter: _HistoryFilter.completed,
                  label: 'Completed',
                  count: completedCount,
                  icon: Icons.task_alt_outlined,
                ),
                optionTile(
                  filter: _HistoryFilter.cancelled,
                  label: 'Cancelled',
                  count: cancelledCount,
                  icon: Icons.event_busy_outlined,
                ),
                optionTile(
                  filter: _HistoryFilter.past,
                  label: 'Past sessions',
                  count: pastCount,
                  icon: Icons.schedule_outlined,
                ),
                optionTile(
                  filter: _HistoryFilter.expired,
                  label: 'Expired holds',
                  count: expiredCount,
                  icon: Icons.timer_off_outlined,
                ),
                optionTile(
                  filter: _HistoryFilter.refunded,
                  label: 'Refunded',
                  count: refundedCount,
                  icon: Icons.receipt_long_outlined,
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          minimumSize: const Size(0, 48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () => Navigator.pop(ctx, tempFilter),
                        child: const Text('Apply Filters'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ));
        },
      ),
    );

    if (selected != null && mounted) {
      setState(() => _historyFilter = selected);
    }
  }

  Widget _sectionHeader(String title, int count) {
    return Row(
      children: [
        Flexible(child: Eyebrow(title)),
        const SizedBox(width: 8),
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: .08),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            '$count',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _emptyState(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    Widget? action,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: .08),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 24, color: AppColors.primary),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.inkSoft,
                  height: 1.4,
                ),
            textAlign: TextAlign.center,
          ),
          if (action != null) ...[
            const SizedBox(height: 16),
            action,
          ],
        ],
      ),
    );
  }

  Widget _buildFindCoachButton() {
    return FilledButton.icon(
      onPressed: _onFindCoachPressed,
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      icon: const Icon(Icons.search_rounded, size: 18),
      label: const Text(
        'Find a Coach',
        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
      ),
    );
  }

  MemberBookingPhase _phase(Booking booking) {
    final record = widget.recordFor?.call(booking.id);
    if (record != null && widget.serverNowMillis != null) {
      return memberBookingPhase(record, widget.serverNowMillis!);
    }
    return switch (booking.status) {
      BookingStatus.confirmed ||
      BookingStatus.pending =>
        MemberBookingPhase.upcoming,
      BookingStatus.completed => MemberBookingPhase.completed,
      BookingStatus.cancelled => MemberBookingPhase.cancelled
    };
  }

  int _compareHistory(Booking a, Booking b) {
    final aStart = widget.recordFor?.call(a.id)?.startAtMillis ??
        a.start.millisecondsSinceEpoch;
    final bStart = widget.recordFor?.call(b.id)?.startAtMillis ??
        b.start.millisecondsSinceEpoch;
    final timeOrder = bStart.compareTo(aStart);
    return timeOrder == 0 ? a.id.compareTo(b.id) : timeOrder;
  }

  Widget _card(Booking booking, bool live) {
    final record = widget.recordFor?.call(booking.id);
    final phase = _phase(booking);
    final pending = record != null
        ? record.rawStatus == 'pending_hold'
        : booking.status == BookingStatus.pending;
    final now = widget.serverNowMillis;
    final canReschedule = phase == MemberBookingPhase.upcoming &&
        (record == null ||
            now == null ||
            record.startAtMillis - now >= 24 * 3600000);
    final canCancel = phase == MemberBookingPhase.upcoming &&
        (pending ||
            record == null ||
            now == null ||
            record.startAtMillis - now >= 12 * 3600000);
    return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: BookingCard(
          messageIcon: widget.messageIconFor?.call(booking),
          booking: booking,
          locationLabel: widget.locationFor?.call(booking),
          record: record,
          live: live,
          statusLabel: widget.statusLabels[booking.id] ??
              (record != null && now != null
                  ? memberBookingStatus(record, now)
                  : null),
          photo: widget.coachPhotoBuilder?.call(booking),
          coachInfoFuture: widget.coachInfoFor?.call(booking.coachId),
          coachSpecialty: widget.coachSpecialtyFor?.call(booking.coachId),
          details: widget.details[booking.id],
          onPayment: widget.onPayment == null
              ? null
              : () => widget.onPayment!(booking.id),
          onNotes:
              widget.onNotes == null ? null : () => widget.onNotes!(booking),
          onReschedule: canReschedule
              ? (live
                  ? widget.onRescheduleBooking == null
                      ? null
                      : () => widget.onRescheduleBooking!(booking)
                  : () => _reschedule(booking))
              : null,
          onCancel: canCancel
              ? (live
                  ? pending
                      ? widget.onCancelHold == null
                          ? null
                          : (_) => widget.onCancelHold!(booking.id)
                      : widget.onCancelBooking == null
                          ? null
                          : (detailsContext) =>
                              widget.onCancelBooking!(booking, detailsContext)
                  : (_) => _cancel(booking))
              : null,
          onMessage: live &&
                  record != null &&
                  !['confirmed', 'completed'].contains(record.rawStatus)
              ? null
              : live
                  ? widget.onMessage == null
                      ? null
                      : () => widget.onMessage!(booking)
                  : () => _message(booking),
          onRate: booking.status == BookingStatus.completed
              ? (live
                  ? widget.onReview == null
                      ? null
                      : () => widget.onReview!(booking.id)
                  : () => _rate(booking))
              : null,
          onBookAgain: !live && booking.status == BookingStatus.cancelled
              ? () => _bookAgain(booking)
              : null,
        ));
  }

  @override
  Widget build(BuildContext context) {
    final mock = widget.persistedBookings == null
        ? context.watch<BookingBloc>().state
        : null;
    final bookings = widget.persistedBookings == null
        ? [
            ...mock!.memberUpcoming,
            ...mock.memberCompleted,
            ...mock.memberCancelled
          ]
        : visiblePersistedBookings(widget.persistedBookings!, widget.recordFor);
    List<Booking> group(MemberBookingPhase phase) =>
        bookings.where((b) => _phase(b) == phase).toList();
    final current = group(MemberBookingPhase.upcoming);
    bool awaitingPayment(Booking b) =>
        widget.recordFor?.call(b.id)?.rawStatus == 'pending_hold' ||
        b.status == BookingStatus.pending;
    final upcoming = current.where((b) => !awaitingPayment(b)).toList();
    final awaiting = current.where(awaitingPayment).toList();
    final past = group(MemberBookingPhase.past),
        elapsed = group(MemberBookingPhase.holdElapsed);
    final completed = group(MemberBookingPhase.completed),
        cancelled = group(MemberBookingPhase.cancelled),
        expired = group(MemberBookingPhase.expired),
        refunded = group(MemberBookingPhase.refunded);
    final historyCount = past.length +
        elapsed.length +
        completed.length +
        cancelled.length +
        expired.length +
        refunded.length;

    final live = widget.persistedBookings != null;
    final tab = _currentTab(current.length, historyCount);
    final filteredHistory = switch (_historyFilter) {
      _HistoryFilter.all => [
          ...refunded,
          ...past,
          ...elapsed,
          ...completed,
          ...cancelled,
          ...expired,
        ],
      _HistoryFilter.refunded => refunded,
      _HistoryFilter.past => [...past, ...elapsed],
      _HistoryFilter.completed => completed,
      _HistoryFilter.cancelled => cancelled,
      _HistoryFilter.expired => expired,
    };
    filteredHistory.sort(_compareHistory);
    Widget body = ListView(
        key: const PageStorageKey('member-booking-scroll'),
        physics: widget.onRefresh == null
            ? null
            : const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          if (widget.header != null) widget.header!,
          _buildMainTabs(tab, current.length, historyCount),
          if (tab == _MainBookingTab.upcoming) ...[
            _sectionHeader('Upcoming', upcoming.length),
            if (current.isEmpty)
              _emptyState(context,
                  icon: Icons.event_available_outlined,
                  title: 'No upcoming sessions',
                  subtitle:
                      'You have no scheduled sessions. Find a coach to book a consultation.',
                  action: _buildFindCoachButton()),
            ...upcoming.map((b) => _card(b, live)),
            if (awaiting.isNotEmpty) ...[
              _sectionHeader('Awaiting Payment', awaiting.length),
              ...awaiting.map((b) => _card(b, live)),
            ],
          ] else ...[
            _buildHistoryFilterBar(
              totalCount: historyCount,
              currentCount: filteredHistory.length,
              completedCount: completed.length,
              cancelledCount: cancelled.length,
              pastCount: past.length + elapsed.length,
              expiredCount: expired.length,
              refundedCount: refunded.length,
            ),
            if (filteredHistory.isEmpty)
              _emptyState(
                context,
                icon: _historyFilter == _HistoryFilter.all
                    ? Icons.history_rounded
                    : Icons.filter_alt_off_outlined,
                title: _historyFilter == _HistoryFilter.all
                    ? 'No session history'
                    : 'No ${_historyFilterName(_historyFilter).toLowerCase()}',
                subtitle: _historyFilter == _HistoryFilter.all
                    ? 'Past coaching sessions and booking updates will appear here.'
                    : 'Try selecting another status or clearing your filter to view other sessions.',
                action: _historyFilter == _HistoryFilter.all
                    ? _buildFindCoachButton()
                    : OutlinedButton(
                        onPressed: () =>
                            setState(() => _historyFilter = _HistoryFilter.all),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 42),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text('Clear filter'),
                      ),
              )
            else
              ...filteredHistory.map((b) => _card(b, live)),
          ],
        ]);
    if (widget.onRefresh != null) {
      body = RefreshIndicator(
        onRefresh: widget.onRefresh!,
        notificationPredicate: (notification) =>
            notification.depth == 0 &&
            notification.metrics.axis == Axis.vertical,
        child: body,
      );
    }
    return widget.embedded
        ? body
        : Scaffold(
            backgroundColor: const Color(0xFFF8F7FC),
            appBar: AppBar(
              backgroundColor: AppColors.surface,
              foregroundColor: AppColors.ink,
              elevation: 0,
              scrolledUnderElevation: 0,
              title: const Text('My Bookings'),
            ),
            body: SafeArea(top: false, child: body),
          );
  }

  void _bookAgain(Booking b) {
    final coach = _coachById(b.coachId);
    if (coach == null) return;
    Navigator.push(context,
        MaterialPageRoute(builder: (_) => CoachProfileScreen(coach: coach)));
  }

  Future<void> _reschedule(Booking b) async {
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => RescheduleScreen(booking: b)));
    if (mounted) setState(() {});
  }

  void _message(Booking b) {
    Navigator.push(context,
        MaterialPageRoute(builder: (_) => MessageCoachScreen(booking: b)));
  }

  Future<void> _cancel(Booking b) async {
    String? reason = _cancelReasons.first;
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
              20, 16, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: AppColors.hairline,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Text(
                'Cancel this session?',
                style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.hairline),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: AppColors.primaryTint,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Center(
                        child: Text(
                          b.coachName.trim().isNotEmpty
                              ? b.coachName.trim()[0].toUpperCase()
                              : 'C',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            b.coachName,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${_formatSessionTime(b.start)}  ·  ${b.branch}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.inkSoft,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.dangerTint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: AppColors.danger,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Cancelling frees the slot for other members. You can cancel up to 12 hours before the start time.',
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.35,
                          color: AppColors.danger,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Eyebrow('Reason'),
              RadioGroup<String>(
                groupValue: reason,
                onChanged: (v) => setSheet(() => reason = v),
                child: Column(
                  children: _cancelReasons.map((r) {
                    final isSelected = reason == r;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: InkWell(
                        onTap: () => setSheet(() => reason = r),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 11),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? AppColors.primaryTint
                                : AppColors.surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.hairline,
                              width: isSelected ? 1.5 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                isSelected
                                    ? Icons.radio_button_checked
                                    : Icons.radio_button_off,
                                size: 19,
                                color: isSelected
                                    ? AppColors.primary
                                    : AppColors.inkSoft,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  r,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: isSelected
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                    color: isSelected
                                        ? AppColors.primary
                                        : AppColors.ink,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Keep booking', maxLines: 1),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.danger,
                        minimumSize: const Size(0, 48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Cancel session', maxLines: 1),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    context.read<BookingBloc>().add(BookingCancelled(
        b.id, 'Member requested — ${reason ?? _cancelReasons.first}.'));
    if (mounted) showToast(context, 'Session cancelled.');
  }

  Future<void> _rate(Booking b) async {
    int stars = 0;
    final controller = TextEditingController();
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          const starFeedback = [
            '',
            'Needs improvement',
            'Fair session',
            'Good workout',
            'Very good!',
            'Outstanding session!'
          ];
          return Padding(
            padding: EdgeInsets.fromLTRB(
                20, 16, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: AppColors.hairline,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Text('Rate your session',
                    style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        )),
                const SizedBox(height: 4),
                Text('with ${b.coachName}',
                    style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                          color: AppColors.inkSoft,
                        )),
                const SizedBox(height: 16),
                Center(
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(5, (i) {
                          return IconButton(
                            iconSize: 36,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            onPressed: () => setSheet(() => stars = i + 1),
                            icon: Icon(
                              i < stars
                                  ? Icons.star_rounded
                                  : Icons.star_outline_rounded,
                              color: AppColors.accent,
                            ),
                          );
                        }),
                      ),
                      if (stars > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.accentTint,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              starFeedback[stars],
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.accent,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: controller,
                  maxLength: 500,
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: 'Anything you want to add?',
                    contentPadding: const EdgeInsets.all(14),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: AppColors.hairline),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: AppColors.hairline),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(
                          color: AppColors.primary, width: 1.5),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      minimumSize: const Size(0, 48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: stars == 0 ? null : () => Navigator.pop(ctx),
                    child: const Text('Submit review'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    final reviewText = controller.text.trim();
    controller.dispose();
    if (stars == 0 || !mounted) return;
    context.read<BookingBloc>().add(BookingRated(b.id));
    setState(() {
      final coach = _coachById(b.coachId);
      if (coach != null) {
        coach.topReviews.insert(
          0,
          CoachReview(
            context.read<MemberProfileRepository>().memberName,
            stars,
            reviewText,
            DateTime.now(),
          ),
        );
      }
    });
    if (mounted) showToast(context, 'Thanks for your review.');
  }
}
