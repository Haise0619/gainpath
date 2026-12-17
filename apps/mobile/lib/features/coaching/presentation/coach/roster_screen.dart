import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_domain/gainpath_domain.dart'
    show PersistedBookingRecord;
import 'package:gainpath_ui/gainpath_ui.dart';

import '../../application/booking_bloc.dart';
import '../../application/coach_group_classes_controller.dart';
import '../member/booking_details_screen.dart' show resolveBranchLocation;
import 'coach_group_class_details_screen.dart';
import 'coach_session_details_screen.dart';
import '../shared/coach_session_presentation.dart';
import '../shared/persisted_booking_presentation.dart';
import '../shared/booking_status_clock.dart';

const Color _groupClassOrange = Color(0xFFEA580C);
const Color _groupClassOrangeTint = Color(0xFFFFF3E8);

/// Available status filters for coach appointment schedule.
enum CoachStatusFilter {
  all('All'),
  confirmed('Confirmed'),
  inProgress('In progress'),
  awaitingNotes('Awaiting notes'),
  pending('Pending hold'),
  completed('Completed'),
  cancelled('Cancelled'),
  expired('Expired'),
  holdElapsed('Hold time elapsed'),
  refunded('Refunded');

  const CoachStatusFilter(this.label);
  final String label;
}

/// Date range scoping within the Coach schedule.
enum CoachDateScope {
  selectedDay('Selected Day'),
  next7Days('Next 7 Days'),
  thisWeek('This Week'),
  allDates('All Dates');

  const CoachDateScope(this.label);
  final String label;
}

/// Main tabs for the Coach Roster Dashboard.
enum _RosterTab { schedule, history }

/// AD-M9.1 / Mindbody & Square Appointments-inspired Coach Schedule Dashboard.
///
/// Provides a clear, modern Daily Schedule & Session Management experience:
/// - Sticky header with expandable search, status/date filter sheet, and message inbox badge.
/// - Schedule / History tabs.
/// - Interactive 7-day horizontal calendar rail with quick "Today" jump and date picker.
/// - Daily summary (total sessions, completed, pending notes).
/// - Next session highlight card with direct quick actions.
/// - Needs Attention banner for ended sessions without notes.
/// - Compact, chronologically ordered session appointment cards (~130–160dp).
/// - Dedicated 9-section CoachSessionDetailsScreen on tap.
class CoachRosterScreen extends StatefulWidget {
  const CoachRosterScreen({
    super.key,
    this.persistedBookings,
    this.groupClassesBuilder,
    this.groupClassesController,
    this.onLoadGroupClassDetail,
    this.onMarkGroupClassAttendance,
    this.groupClassDates = const [],
    this.statusLabels = const {},
    this.details = const {},
    this.onMessage,
    this.messageIconFor,
    this.onNotes,
    this.onCancel,
    this.onPosture,
    this.showAllDates = false,
    this.historyRange,
    this.onRangeChanged,
    this.onOpenMessages,
    this.messagesIcon,
    this.todayLocalDate,
    this.serverNowMillis,
    this.recordFor,
    this.onRefresh,
    this.header,
    this.loadingHistory = false,
    this.historyLoadFailed = false,
    this.loadingOlderHistory = false,
    this.olderHistoryFailed = false,
    this.onLoadOlderHistory,
  });

  final Widget Function(DateTime day, CoachDateScope dateScope, bool history,
      String query, String status, int nowMillis)? groupClassesBuilder;
  final CoachGroupClassesController? groupClassesController;
  final LoadCoachGroupClassDetail? onLoadGroupClassDetail;
  final MarkCoachGroupClassAttendance? onMarkGroupClassAttendance;
  final List<DateTime> groupClassDates;
  final List<Booking>? persistedBookings;
  final Map<String, String> statusLabels;
  final Map<String, Widget> details;
  final Widget? header;
  final void Function(Booking)? onMessage;
  final Widget? Function(Booking)? messageIconFor;
  final void Function(Booking)? onNotes;
  final void Function(Booking)? onCancel;
  final void Function(Booking)? onPosture;
  final bool showAllDates;
  final bool? historyRange;
  final void Function(bool showHistory)? onRangeChanged;
  final VoidCallback? onOpenMessages;
  final Widget? messagesIcon;
  final String? todayLocalDate;
  final int? serverNowMillis;
  final PersistedBookingRecord? Function(String bookingId)? recordFor;
  final Future<void> Function()? onRefresh;
  final bool loadingHistory, historyLoadFailed;
  final bool loadingOlderHistory, olderHistoryFailed;
  final VoidCallback? onLoadOlderHistory;

  @override
  State<CoachRosterScreen> createState() => _CoachRosterScreenState();
}

class _CoachRosterScreenState extends State<CoachRosterScreen>
    with SingleTickerProviderStateMixin {
  _RosterTab _currentTab = _RosterTab.schedule;
  CoachStatusFilter _statusFilter = CoachStatusFilter.all;
  CoachDateScope _dateScope = CoachDateScope.selectedDay;
  String _historySubFilter =
      'All'; // 'All', 'Completed', 'Cancelled', 'Expired'

  bool _isSearchExpanded = false;
  final _searchController = TextEditingController();
  late final _historyScroll = ScrollController(keepScrollOffset: false)
    ..addListener(_loadNearHistoryEnd);
  String _searchQuery = '';

  late DateTime _selectedDate;
  late final AnimationController _reveal;
  final _phaseElapsed = Stopwatch();

  static const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _monthNames = [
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

  @override
  void initState() {
    super.initState();
    _phaseElapsed.start();
    _selectedDate = _parseToday();
    if (widget.historyRange != null) {
      _currentTab =
          widget.historyRange! ? _RosterTab.history : _RosterTab.schedule;
    }
    if (widget.showAllDates) {
      _dateScope = CoachDateScope.allDates;
    }
    _reveal = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    )..forward();
  }

  @override
  void didUpdateWidget(CoachRosterScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.serverNowMillis != oldWidget.serverNowMillis) {
      _phaseElapsed.reset();
    }
    if (widget.historyRange != oldWidget.historyRange &&
        widget.historyRange != null) {
      setState(() {
        _currentTab =
            widget.historyRange! ? _RosterTab.history : _RosterTab.schedule;
      });
    }
    if (widget.todayLocalDate != oldWidget.todayLocalDate &&
        widget.todayLocalDate != null) {
      final parsed = _parseToday();
      if (_isSameDay(_selectedDate, _parseDate(oldWidget.todayLocalDate))) {
        setState(() => _selectedDate = parsed);
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _historyScroll.dispose();
    _reveal.dispose();
    _phaseElapsed.stop();
    super.dispose();
  }

  DateTime _parseToday() {
    if (widget.todayLocalDate != null && widget.todayLocalDate!.contains('-')) {
      final parsed = _parseDate(widget.todayLocalDate);
      if (parsed != null) return parsed;
    }
    if (widget.serverNowMillis != null) {
      final d = DateTime.fromMillisecondsSinceEpoch(widget.serverNowMillis!);
      return DateTime(d.year, d.month, d.day);
    }
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  DateTime? _parseDate(String? raw) {
    if (raw == null) return null;
    final parts = raw.split('-');
    if (parts.length == 3) {
      final y = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      final d = int.tryParse(parts[2]);
      if (y != null && m != null && d != null) {
        return DateTime(y, m, d);
      }
    }
    return null;
  }

  bool _isSameDay(DateTime? a, DateTime? b) {
    if (a == null || b == null) return false;
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  int get _nowMillis => widget.serverNowMillis == null
      ? DateTime.now().millisecondsSinceEpoch
      : widget.serverNowMillis! + _phaseElapsed.elapsedMilliseconds;
  CoachSessionPhase _phase(Booking booking) => coachSessionPhase(booking,
      record: widget.recordFor?.call(booking.id), serverNowMillis: _nowMillis);

  List<Booking> _getRawBookings(bool live) {
    if (widget.persistedBookings != null) {
      return visiblePersistedBookings(
          widget.persistedBookings!, widget.recordFor);
    }
    if (live) {
      return const <Booking>[];
    }
    try {
      return context.watch<BookingBloc>().state.coachRoster;
    } catch (_) {
      try {
        return context.read<BookingRepository>().coachRoster;
      } catch (_) {
        return const <Booking>[];
      }
    }
  }

  bool _matchesStatus(Booking b, CoachStatusFilter filter) {
    if (filter == CoachStatusFilter.all) return true;
    final target = switch (filter) {
      CoachStatusFilter.confirmed => CoachSessionPhase.confirmed,
      CoachStatusFilter.inProgress => CoachSessionPhase.inProgress,
      CoachStatusFilter.awaitingNotes => CoachSessionPhase.awaitingNotes,
      CoachStatusFilter.pending => CoachSessionPhase.pendingHold,
      CoachStatusFilter.holdElapsed => CoachSessionPhase.holdElapsed,
      CoachStatusFilter.completed => CoachSessionPhase.completed,
      CoachStatusFilter.cancelled => CoachSessionPhase.cancelled,
      CoachStatusFilter.expired => CoachSessionPhase.expired,
      CoachStatusFilter.refunded => CoachSessionPhase.refunded,
      CoachStatusFilter.all => null,
    };
    return _phase(b) == target;
  }

  bool _matchesDateScope(Booking b, CoachDateScope scope, DateTime anchorDay) {
    final record = widget.recordFor?.call(b.id);
    DateTime sessionDate;
    if (record != null) {
      final parsed = _parseDate(record.localDate);
      if (parsed != null) {
        sessionDate = parsed;
      } else {
        final d = DateTime.fromMillisecondsSinceEpoch(record.startAtMillis);
        sessionDate = DateTime(d.year, d.month, d.day);
      }
    } else {
      sessionDate = DateTime(b.start.year, b.start.month, b.start.day);
    }

    switch (scope) {
      case CoachDateScope.selectedDay:
        return _isSameDay(sessionDate, anchorDay);
      case CoachDateScope.next7Days:
        final diff = sessionDate.difference(anchorDay).inDays;
        return diff >= 0 && diff < 7;
      case CoachDateScope.thisWeek:
        final startOfWeek =
            anchorDay.subtract(Duration(days: anchorDay.weekday - 1));
        final endOfWeek = startOfWeek.add(const Duration(days: 6));
        return !sessionDate.isBefore(startOfWeek) &&
            !sessionDate.isAfter(endOfWeek);
      case CoachDateScope.allDates:
        return true;
    }
  }

  int get _activeFilterCount {
    var count = 0;
    if (_statusFilter != CoachStatusFilter.all) count++;
    if (_dateScope != CoachDateScope.selectedDay) count++;
    return count;
  }

  void _clearFilters() {
    setState(() {
      _statusFilter = CoachStatusFilter.all;
      _dateScope = CoachDateScope.selectedDay;
      _searchController.clear();
      _searchQuery = '';
      _isSearchExpanded = false;
    });
  }

  void _openDetails(Booking booking) {
    final record = widget.recordFor?.call(booking.id);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CoachSessionDetailsScreen(
          messageIcon: widget.messageIconFor?.call(booking),
          booking: booking,
          record: record,
          live: widget.persistedBookings != null,
          statusLabel: widget.statusLabels[booking.id],
          onMessage: widget.onMessage != null
              ? () => widget.onMessage!(booking)
              : null,
          onNotes:
              widget.onNotes != null ? () => widget.onNotes!(booking) : null,
          onCancel:
              widget.onCancel != null ? () => widget.onCancel!(booking) : null,
          onPosture: widget.onPosture != null
              ? () => widget.onPosture!(booking)
              : null,
          serverNowMillis: _nowMillis,
        ),
      ),
    );
  }

  void _openFilterSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final hasActive = _statusFilter != CoachStatusFilter.all ||
                _dateScope != CoachDateScope.selectedDay;

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: AppColors.hairline,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Text(
                          'Filter Schedule',
                          style:
                              Theme.of(context).textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.ink,
                                  ),
                        ),
                        const Spacer(),
                        if (hasActive)
                          TextButton(
                            onPressed: () {
                              setState(() {
                                _statusFilter = CoachStatusFilter.all;
                                _dateScope = CoachDateScope.selectedDay;
                              });
                              setSheetState(() {});
                            },
                            child: const Text(
                              'Clear all',
                              style: TextStyle(
                                color: AppColors.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Eyebrow('DATE SCOPE'),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: CoachDateScope.values.map((scope) {
                        final isSelected = _dateScope == scope;
                        return ChoiceChip(
                          label: Text(scope.label),
                          selected: isSelected,
                          selectedColor: AppColors.primaryTint,
                          backgroundColor: AppColors.surfaceAlt,
                          labelStyle: TextStyle(
                            fontSize: 12.5,
                            fontWeight:
                                isSelected ? FontWeight.w700 : FontWeight.w500,
                            color:
                                isSelected ? AppColors.primary : AppColors.ink,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.hairline,
                            ),
                          ),
                          onSelected: (selected) {
                            if (selected) {
                              setState(() => _dateScope = scope);
                              setSheetState(() {});
                            }
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 20),
                    const Eyebrow('STATUS'),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: CoachStatusFilter.values.map((status) {
                        final isSelected = _statusFilter == status;
                        return ChoiceChip(
                          label: Text(status.label),
                          selected: isSelected,
                          selectedColor: AppColors.primaryTint,
                          backgroundColor: AppColors.surfaceAlt,
                          labelStyle: TextStyle(
                            fontSize: 12.5,
                            fontWeight:
                                isSelected ? FontWeight.w700 : FontWeight.w500,
                            color:
                                isSelected ? AppColors.primary : AppColors.ink,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.hairline,
                            ),
                          ),
                          onSelected: (selected) {
                            if (selected) {
                              setState(() => _statusFilter = status);
                              setSheetState(() {});
                            }
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () => Navigator.pop(sheetContext),
                        child: const Text(
                          'Apply Filters',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _pickDate() async {
    final today = _parseToday();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: today.subtract(const Duration(days: 365)),
      lastDate: today.add(const Duration(days: 365)),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: AppColors.primary,
              onPrimary: Colors.white,
              onSurface: AppColors.ink,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null && !_isSameDay(picked, _selectedDate)) {
      setState(() {
        _selectedDate = DateTime(picked.year, picked.month, picked.day);
      });
      _reveal
        ..reset()
        ..forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    final gc = widget.groupClassesController;
    Widget clock() => BookingStatusClock(
          serverNowMillis: widget.serverNowMillis,
          elapsedMillis: () => _phaseElapsed.elapsedMilliseconds,
          boundaryMillis: [
            for (final b in widget.persistedBookings ?? <Booking>[])
              ...coachSessionBoundaries(b, widget.recordFor?.call(b.id)),
            if (gc != null)
              for (final row in gc.rows) ...[
                row.startAtMillis,
                row.endAtMillis
              ],
          ],
          builder: (context, _) => _buildRoster(context),
        );
    if (gc == null) return clock();
    return ListenableBuilder(listenable: gc, builder: (_, __) => clock());
  }

  Widget _buildRoster(BuildContext context) {
    final live = widget.persistedBookings != null;
    final allBookings = _getRawBookings(live);
    final today = _parseToday();

    // Query / search filtering
    final filteredBookings = allBookings.where((b) {
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final record = widget.recordFor?.call(b.id);
        final nameMatch = b.memberName.toLowerCase().contains(q) ||
            ((record?.memberDisplayName ?? '').toLowerCase().contains(q));
        final branchMatch =
            ((record?.branchId ?? '').toLowerCase().contains(q)) ||
                b.branch.toLowerCase().contains(q);
        if (!nameMatch && !branchMatch) return false;
      }
      return true;
    }).toList();

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: _buildAppBar(context, allBookings),
      body: widget.onRefresh != null
          ? RefreshIndicator(
              onRefresh: widget.onRefresh!,
              color: AppColors.primary,
              child: _buildBody(context, filteredBookings, allBookings, today),
            )
          : _buildBody(context, filteredBookings, allBookings, today),
    );
  }

  PreferredSizeWidget _buildAppBar(
      BuildContext context, List<Booking> allBookings) {
    final chipHeight = _currentTab == _RosterTab.history
        ? (MediaQuery.textScalerOf(context).scale(12) * 1.4 + 20)
                .clamp(48.0, 100.0) +
            16
        : 0.0;
    return AppBar(
      bottom: PreferredSize(
        preferredSize: Size.fromHeight(64 + chipHeight),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: _buildMainTabs()),
          if (_currentTab == _RosterTab.history)
            SizedBox(height: chipHeight, child: _buildPinnedHistoryFilters()),
        ]),
      ),
      title: _isSearchExpanded
          ? TextField(
              controller: _searchController,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'Search member or branch...',
                hintStyle:
                    const TextStyle(color: AppColors.inkSoft, fontSize: 14),
                border: InputBorder.none,
                isDense: true,
                suffixIcon: IconButton(
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () {
                    setState(() {
                      _searchController.clear();
                      _searchQuery = '';
                      _isSearchExpanded = false;
                    });
                  },
                ),
              ),
              style: const TextStyle(fontSize: 15, color: AppColors.ink),
              onChanged: (val) => setState(() => _searchQuery = val.trim()),
            )
          : const Text('My schedule'),
      actions: [
        if (!_isSearchExpanded)
          IconButton(
            icon: const Icon(Icons.search_rounded),
            tooltip: 'Search schedule',
            onPressed: () => setState(() => _isSearchExpanded = true),
          ),
        Stack(
          alignment: Alignment.center,
          children: [
            IconButton(
              icon: const Icon(Icons.tune_rounded),
              tooltip: 'Filter schedule',
              onPressed: _openFilterSheet,
            ),
            if (_activeFilterCount > 0)
              Positioned(
                top: 8,
                right: 8,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: const BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                  ),
                  constraints: const BoxConstraints(
                    minWidth: 16,
                    minHeight: 16,
                  ),
                  child: Center(
                    child: Text(
                      '$_activeFilterCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        height: 1,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (widget.onOpenMessages != null)
          IconButton(
            icon: widget.messagesIcon ??
                const Icon(Icons.chat_bubble_outline_rounded),
            tooltip: 'Client messages',
            onPressed: widget.onOpenMessages,
          ),
      ],
    );
  }

  Widget _buildBody(
    BuildContext context,
    List<Booking> filteredBookings,
    List<Booking> allBookings,
    DateTime today,
  ) {
    if (_currentTab == _RosterTab.history) {
      return _buildHistoryList(filteredBookings);
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      children: [
        if (widget.header != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: widget.header!,
          ),
        ...[
          // Date strip & quick jump
          _buildDateNavigation(today, allBookings),
          const SizedBox(height: 12),

          // Daily summary
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _buildDailySummary(allBookings, today),
          ),
          const SizedBox(height: 14),

          // Needs Attention banner (if applicable)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _buildNeedsAttentionSection(allBookings),
          ),

          if (widget.groupClassesController == null &&
              widget.groupClassesBuilder != null)
            widget.groupClassesBuilder!(_selectedDate, _dateScope, false,
                _searchQuery, _statusFilter.label, _nowMillis),

          // Section Title & active filters reminder
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _dateScope == CoachDateScope.selectedDay
                        ? 'Timeline'
                        : 'Timeline · ${_dateScope.label}',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.inkSoft,
                          letterSpacing: .3,
                        ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (_statusFilter != CoachStatusFilter.all)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.primaryTint,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      _statusFilter.label,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
              ],
            ),
          ),

          if (widget.groupClassesController != null)
            _buildGroupClassesStatusBanner(widget.groupClassesController!),

          // Unified Schedule Timeline (Coaching + Group Classes)
          _buildScheduleTimeline(allBookings, filteredBookings, today),
        ],
        const SizedBox(height: 48),
      ],
    );
  }

  Widget _buildMainTabs() {
    return Container(
      height: 44,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(
        children: [
          Expanded(
            child: _TabButton(
              title: 'Schedule',
              icon: Icons.calendar_today_rounded,
              isSelected: _currentTab == _RosterTab.schedule,
              onTap: () {
                if (_currentTab != _RosterTab.schedule) {
                  setState(() => _currentTab = _RosterTab.schedule);
                  widget.onRangeChanged?.call(false);
                }
              },
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _TabButton(
              title: 'History',
              icon: Icons.history_rounded,
              isSelected: _currentTab == _RosterTab.history,
              onTap: () {
                if (_currentTab != _RosterTab.history) {
                  setState(() => _currentTab = _RosterTab.history);
                  widget.onRangeChanged?.call(true);
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDateNavigation(DateTime today, List<Booking> allBookings) {
    final isTodaySelected = _isSameDay(_selectedDate, today);

    // Build 7 consecutive days anchored around selected date or today
    final startAnchor = _selectedDate.subtract(const Duration(days: 3));
    final days = List.generate(7, (i) => startAnchor.add(Duration(days: i)));

    // Days with sessions
    final sessionDayKeys = <String>{};
    for (final b in allBookings) {
      final record = widget.recordFor?.call(b.id);
      if (record != null) {
        sessionDayKeys.add(record.localDate);
      } else {
        final d = b.start;
        final y = d.year.toString().padLeft(4, '0');
        final m = d.month.toString().padLeft(2, '0');
        final day = d.day.toString().padLeft(2, '0');
        sessionDayKeys.add('$y-$m-$day');
      }
    }

    for (final date in widget.groupClassDates) {
      sessionDayKeys.add('${date.year.toString().padLeft(4, '0')}-'
          '${date.month.toString().padLeft(2, '0')}-'
          '${date.day.toString().padLeft(2, '0')}');
    }
    if (widget.groupClassesController != null) {
      for (final row in widget.groupClassesController!.rows) {
        if (row.status == 'Cancelled') continue;
        final d = row.localStart;
        sessionDayKeys.add('${d.year.toString().padLeft(4, '0')}-'
            '${d.month.toString().padLeft(2, '0')}-'
            '${d.day.toString().padLeft(2, '0')}');
      }
    }

    final dateTitle = isTodaySelected
        ? 'Today · ${_dayNames[_selectedDate.weekday - 1]}, ${_selectedDate.day} ${_monthNames[_selectedDate.month - 1]}'
        : '${_dayNames[_selectedDate.weekday - 1]}, ${_selectedDate.day} ${_monthNames[_selectedDate.month - 1]} ${_selectedDate.year}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  dateTitle,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (!isTodaySelected)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: AppColors.primary,
                  ),
                  onPressed: () {
                    setState(() => _selectedDate = today);
                    _reveal
                      ..reset()
                      ..forward();
                  },
                  icon: const Icon(Icons.today_rounded, size: 16),
                  label: const Text(
                    'Today',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ),
              IconButton(
                icon: const Icon(Icons.calendar_month_outlined, size: 20),
                tooltip: 'Choose date',
                color: AppColors.inkSoft,
                visualDensity: VisualDensity.compact,
                onPressed: _pickDate,
              ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 2, 16, 0),
          child: Text(
            'Malaysia Time (MYT · UTC+8)',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: AppColors.inkSoft,
            ),
          ),
        ),
        const SizedBox(height: 8),

        // Horizontal 7-Day calendar rail
        SizedBox(
          height: 76,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            itemCount: days.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final d = days[index];
              final isSelected = _isSameDay(d, _selectedDate);
              final isDayToday = _isSameDay(d, today);

              final yStr = d.year.toString().padLeft(4, '0');
              final mStr = d.month.toString().padLeft(2, '0');
              final dStr = d.day.toString().padLeft(2, '0');
              final hasSession = sessionDayKeys.contains('$yStr-$mStr-$dStr');

              return _DayRailCell(
                weekday: _dayNames[d.weekday - 1],
                dayNumber: '${d.day}',
                isSelected: isSelected,
                isToday: isDayToday,
                hasSession: hasSession,
                onTap: () {
                  if (!isSelected) {
                    setState(() => _selectedDate = d);
                    _reveal
                      ..reset()
                      ..forward();
                  }
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildDailySummary(List<Booking> allBookings, DateTime today) {
    // Calculate sessions on the selected day
    final daySessions = allBookings.where((b) {
      return _matchesDateScope(b, CoachDateScope.selectedDay, _selectedDate);
    }).toList();

    final total = daySessions
        .where((b) => const {
              CoachSessionPhase.confirmed,
              CoachSessionPhase.inProgress,
              CoachSessionPhase.pendingHold,
            }.contains(_phase(b)))
        .length;
    final completed = daySessions.where((b) {
      final record = widget.recordFor?.call(b.id);
      return record?.rawStatus == 'completed' ||
          b.status == BookingStatus.completed;
    }).length;

    final pendingNotes =
        daySessions.where((b) => _phase(b).canWriteNotes).length;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.hairline),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: _SummaryColumn(
              value: '$total',
              label: '1:1 scheduled',
              color: AppColors.primary,
            ),
          ),
          Container(width: 1, height: 28, color: AppColors.hairline),
          Expanded(
            child: _SummaryColumn(
              value: '$completed',
              label: 'Completed',
              color: AppColors.success,
            ),
          ),
          Container(width: 1, height: 28, color: AppColors.hairline),
          Expanded(
            child: _SummaryColumn(
              value: '$pendingNotes',
              label: 'Notes Due',
              color: pendingNotes > 0 ? AppColors.warning : AppColors.inkSoft,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNeedsAttentionSection(List<Booking> allBookings) {
    final pendingNotesBookings =
        allBookings.where((b) => _phase(b).canWriteNotes).toList();

    if (pendingNotesBookings.isEmpty) {
      return const SizedBox.shrink();
    }

    final count = pendingNotesBookings.length;
    final first = pendingNotesBookings.first;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.accentTint,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.warning.withValues(alpha: .3)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: .15),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.assignment_late_outlined,
              color: AppColors.warning,
              size: 18,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  count == 1
                      ? '1 session needs consultation notes'
                      : '$count sessions need consultation notes',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Tap to write notes for ${first.memberName}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.inkSoft,
                  ),
                ),
              ],
            ),
          ),
          if (widget.onNotes != null)
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: AppColors.primary,
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              onPressed: () => widget.onNotes!(first),
              child: const Text(
                'Write',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
            ),
        ],
      ),
    );
  }

  String? _findNextUpBookingId(List<Booking> allBookings, DateTime today) {
    final todaySessions = allBookings.where((b) {
      return _matchesDateScope(b, CoachDateScope.selectedDay, today);
    }).toList();

    Booking? nextSession;
    var earliestStart = double.infinity;

    for (final b in todaySessions) {
      final record = widget.recordFor?.call(b.id);
      final rawStatus = record?.rawStatus.toLowerCase();
      final isConfirmed =
          rawStatus == 'confirmed' || b.status == BookingStatus.confirmed;

      if (!isConfirmed) continue;
      final start =
          (record?.startAtMillis ?? b.start.millisecondsSinceEpoch).toDouble();
      final end = (record?.endAtMillis ??
              b.start
                  .add(Duration(minutes: b.durationMin))
                  .millisecondsSinceEpoch)
          .toDouble();

      if (end > _nowMillis && start < earliestStart) {
        earliestStart = start;
        nextSession = b;
      }
    }
    return nextSession?.id;
  }

  int _bookingStartMillis(Booking b) =>
      widget.recordFor?.call(b.id)?.startAtMillis ??
      b.start.millisecondsSinceEpoch;

  DateTime _bookingLocalDate(Booking b) {
    final record = widget.recordFor?.call(b.id);
    if (record != null) {
      final parsed = DateTime.tryParse(record.localDate);
      if (parsed != null)
        return DateTime(parsed.year, parsed.month, parsed.day);
    }
    return DateTime(b.start.year, b.start.month, b.start.day);
  }

  String _dayKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _dayHeaderLabel(DateTime d) =>
      '${_dayNames[d.weekday - 1]}, ${d.day} ${_monthNames[d.month - 1]} ${d.year}';

  bool _matchesGroupClass(
    CoachGroupClass row, {
    required bool history,
    required String statusFilterLabel,
  }) {
    final currentNow = _nowMillis;
    if (row.isHistory(currentNow) != history) return false;
    final label = row.label(currentNow);
    if (statusFilterLabel != 'All' &&
        !(statusFilterLabel == 'Confirmed' && label == 'Upcoming') &&
        statusFilterLabel.toLowerCase() != label.toLowerCase()) {
      return false;
    }
    final q = _searchQuery.trim().toLowerCase();
    if (q.isNotEmpty &&
        !'${row.title} ${row.category} ${row.branchName} ${row.venue}'
            .toLowerCase()
            .contains(q)) {
      return false;
    }
    if (history || _dateScope == CoachDateScope.allDates) return true;
    final d =
        DateTime(row.localStart.year, row.localStart.month, row.localStart.day);
    final anchor =
        DateTime(_selectedDate.year, _selectedDate.month, _selectedDate.day);
    if (_dateScope == CoachDateScope.selectedDay) return d == anchor;
    if (_dateScope == CoachDateScope.next7Days) {
      final diff = d.difference(anchor).inDays;
      return diff >= 0 && diff < 7;
    }
    final start = anchor.subtract(Duration(days: anchor.weekday - 1));
    return !d.isBefore(start) && d.isBefore(start.add(const Duration(days: 7)));
  }

  Future<void> _openGroupClassDetails(CoachGroupClass row) async {
    final loadDetail = widget.onLoadGroupClassDetail;
    final controller = widget.groupClassesController;
    if (loadDetail == null || controller == null) return;
    final updated = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => CoachGroupClassDetailsScreen(
          initialClass: row,
          loadDetail: loadDetail,
          markAttendance: widget.onMarkGroupClassAttendance,
          isCurrent: controller.isCurrent,
          nowMillis: controller.serverNowMillis ?? _nowMillis,
        ),
      ),
    );
    if (updated == true && controller.isCurrent()) {
      await controller.refresh();
    }
  }

  Widget _buildGroupClassesStatusBanner(
      CoachGroupClassesController controller) {
    if (!controller.isCurrent()) return const SizedBox.shrink();
    if (!controller.loading && controller.error == null) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (controller.loading)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          if (controller.error != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.hairline),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline,
                      size: 18, color: AppColors.inkSoft),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      controller.error!,
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                  TextButton(
                    onPressed: controller.refresh,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildScheduleTimeline(
    List<Booking> allBookings,
    List<Booking> filteredBookings,
    DateTime today,
  ) {
    final activeSessions = filteredBookings.where((b) {
      if (!_matchesStatus(b, _statusFilter)) return false;
      return _matchesDateScope(b, _dateScope, _selectedDate);
    }).toList();

    final gc = widget.groupClassesController;
    final activeClasses = gc != null && gc.isCurrent()
        ? gc.rows
            .where((row) => _matchesGroupClass(
                  row,
                  history: false,
                  statusFilterLabel: _statusFilter.label,
                ))
            .toList()
        : const <CoachGroupClass>[];

    final items = <_TimelineItem>[
      for (final b in activeSessions)
        _TimelineItem.coaching(
          booking: b,
          startMillis: _bookingStartMillis(b),
          localDate: _bookingLocalDate(b),
        ),
      for (final c in activeClasses)
        _TimelineItem.groupClass(
          groupClass: c,
          startMillis: c.startAtMillis,
          localDate:
              DateTime(c.localStart.year, c.localStart.month, c.localStart.day),
        ),
    ]..sort((a, b) => a.startMillis.compareTo(b.startMillis));

    if (items.isEmpty) {
      return _buildEmptyState(
        title: _statusFilter != CoachStatusFilter.all
            ? 'No ${_statusFilter.label.toLowerCase()} sessions found'
            : 'No sessions scheduled',
        message: _dateScope == CoachDateScope.selectedDay
            ? 'No appointments or classes are scheduled for ${_selectedDate.day} ${_monthNames[_selectedDate.month - 1]}.'
            : 'No appointments or classes match the current filter criteria.',
        actionLabel:
            _activeFilterCount > 0 ? 'Clear filters' : 'Choose another date',
        onAction: _activeFilterCount > 0 ? _clearFilters : _pickDate,
      );
    }

    final nextUpId = _findNextUpBookingId(allBookings, today);
    final showDateHeaders = _dateScope != CoachDateScope.selectedDay;
    String? lastDayKey;

    final children = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final key = _dayKey(item.localDate);
      if (showDateHeaders && key != lastDayKey) {
        lastDayKey = key;
        children.add(
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 10, bottom: 8),
            child: Text(
              _dayHeaderLabel(item.localDate),
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.inkSoft,
                letterSpacing: .2,
              ),
            ),
          ),
        );
      }
      final isLastInGroup = i == items.length - 1 ||
          (showDateHeaders && _dayKey(items[i + 1].localDate) != key);
      children.add(_buildTimelineEntry(
        item,
        isNextUp: item.booking?.id != null && item.booking!.id == nextUpId,
        isLast: isLastInGroup,
      ));
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  Widget _buildTimelineEntry(
    _TimelineItem item, {
    bool isNextUp = false,
    bool isLast = false,
  }) {
    if (item.booking != null) {
      final b = item.booking!;
      final record = widget.recordFor?.call(b.id);
      return _TimelineSessionRow(
        booking: b,
        record: record,
        serverNowMillis: _nowMillis,
        statusLabel: widget.statusLabels[b.id],
        isNextUp: isNextUp,
        isLast: isLast,
        onTap: () => _openDetails(b),
        onMessage: widget.onMessage != null ? () => widget.onMessage!(b) : null,
        onNotes: widget.onNotes != null ? () => widget.onNotes!(b) : null,
        onCancel: widget.onCancel != null ? () => widget.onCancel!(b) : null,
      );
    }
    final c = item.groupClass!;
    return _TimelineGroupClassRow(
      groupClass: c,
      serverNowMillis: _nowMillis,
      isLast: isLast,
      onTap: widget.onLoadGroupClassDetail != null
          ? () => _openGroupClassDetails(c)
          : null,
    );
  }

  Widget _buildPinnedHistoryFilters() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            'All',
            'Awaiting notes',
            'Completed',
            'Cancelled',
            'Expired',
            'Hold time elapsed',
            'Refunded'
          ].map((sub) {
            final isSelected = _historySubFilter == sub;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                label: Text(sub),
                selected: isSelected,
                selectedColor: AppColors.primaryTint,
                backgroundColor: AppColors.surface,
                labelStyle: TextStyle(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? AppColors.primary : AppColors.inkSoft,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: BorderSide(
                    color: isSelected ? AppColors.primary : AppColors.hairline,
                  ),
                ),
                onSelected: (_) {
                  setState(() => _historySubFilter = sub);
                },
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  void _loadNearHistoryEnd() {
    if (!mounted ||
        _currentTab != _RosterTab.history ||
        widget.olderHistoryFailed ||
        widget.onLoadOlderHistory == null ||
        !_historyScroll.hasClients ||
        !_historyScroll.position.hasContentDimensions ||
        !TickerMode.of(context) ||
        !(ModalRoute.of(context)?.isCurrent ?? true)) {
      return;
    }
    if (_historyScroll.position.extentAfter < 240) {
      widget.onLoadOlderHistory!();
    }
  }

  Widget _buildHistoryList(List<Booking> filteredBookings) {
    final historySessions = filteredBookings.where((b) {
      final phase = _phase(b);
      return phase.isHistory &&
          (_historySubFilter == 'All' || phase.label == _historySubFilter);
    }).toList();

    final gc = widget.groupClassesController;
    final historyClasses = gc != null && gc.isCurrent()
        ? gc.rows
            .where((row) => _matchesGroupClass(
                  row,
                  history: true,
                  statusFilterLabel: _historySubFilter,
                ))
            .toList()
        : const <CoachGroupClass>[];

    final items = <_TimelineItem>[
      for (final b in historySessions)
        _TimelineItem.coaching(
          booking: b,
          startMillis: _bookingStartMillis(b),
          localDate: _bookingLocalDate(b),
        ),
      for (final c in historyClasses)
        _TimelineItem.groupClass(
          groupClass: c,
          startMillis: c.startAtMillis,
          localDate:
              DateTime(c.localStart.year, c.localStart.month, c.localStart.day),
        ),
    ]..sort((a, b) {
        final time = b.startMillis.compareTo(a.startMillis);
        if (time != 0) return time;
        final aId = a.booking?.id ?? a.groupClass!.id;
        final bId = b.booking?.id ?? b.groupClass!.id;
        return bId.compareTo(aId);
      });

    if (widget.onLoadOlderHistory != null && !widget.olderHistoryFailed) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _loadNearHistoryEnd());
    }
    final header = widget.header;
    final leading = [
      if (widget.groupClassesController == null &&
          widget.groupClassesBuilder != null)
        widget.groupClassesBuilder!(_selectedDate, _dateScope, true,
            _searchQuery, _historySubFilter, _nowMillis),
      if (header != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: header,
        ),
      if (gc != null) _buildGroupClassesStatusBanner(gc),
      if (items.isNotEmpty)
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            'Malaysia Time (MYT · UTC+8)',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: AppColors.inkSoft,
            ),
          ),
        ),
      if (widget.historyLoadFailed)
        Center(
          child: TextButton(
            onPressed: widget.onRefresh,
            child: const Text('Retry history'),
          ),
        )
      else if (items.isEmpty &&
          !widget.loadingHistory &&
          !widget.loadingOlderHistory &&
          !widget.olderHistoryFailed &&
          widget.onLoadOlderHistory == null)
        _buildEmptyState(
          title: 'No past coaching sessions',
          message:
              'You have no past ${_historySubFilter == "All" ? "" : _historySubFilter.toLowerCase()} sessions recorded.',
          actionLabel: 'Return to Schedule',
          onAction: () {
            setState(() => _currentTab = _RosterTab.schedule);
            widget.onRangeChanged?.call(false);
          },
        ),
    ];
    final total = leading.length + items.length;
    return ListView.builder(
      key: const ValueKey('coach-history-list'),
      controller: _historyScroll,
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: total + 1,
      itemBuilder: (context, index) {
        if (index < leading.length) return leading[index];
        if (index == total) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 48),
            child: widget.loadingOlderHistory
                ? const Center(
                    child: SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        semanticsLabel: 'Loading older bookings',
                      ),
                    ),
                  )
                : widget.olderHistoryFailed
                    ? Center(
                        child: TextButton(
                          onPressed: widget.onLoadOlderHistory,
                          child: const Text('Retry loading older bookings'),
                        ),
                      )
                    : const SizedBox.shrink(),
          );
        }
        final itemIndex = index - leading.length;
        final item = items[itemIndex];
        final key = _dayKey(item.localDate);
        final prevKey =
            itemIndex > 0 ? _dayKey(items[itemIndex - 1].localDate) : null;
        final nextKey = itemIndex < items.length - 1
            ? _dayKey(items[itemIndex + 1].localDate)
            : null;
        final showHeader = key != prevKey;
        final isLastInGroup = key != nextKey;

        return Padding(
          key: ValueKey(item.booking?.id ?? 'gc-${item.groupClass!.id}'),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showHeader)
                Padding(
                  padding:
                      EdgeInsets.only(top: itemIndex == 0 ? 4 : 10, bottom: 8),
                  child: Text(
                    _dayHeaderLabel(item.localDate),
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.inkSoft,
                      letterSpacing: .2,
                    ),
                  ),
                ),
              _buildTimelineEntry(item, isLast: isLastInGroup),
            ],
          ),
        );
      },
    );
  }

  Widget _buildEmptyState({
    required String title,
    required String message,
    required String actionLabel,
    required VoidCallback onAction,
  }) {
    return Container(
      margin: const EdgeInsets.all(24),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(
                color: AppColors.surfaceAlt,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.event_busy_rounded,
                size: 32,
                color: AppColors.inkSoft,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              message,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.inkSoft,
                height: 1.4,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
                side: const BorderSide(color: AppColors.primary),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: onAction,
              child: Text(actionLabel),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// SUB-WIDGETS & PRESENTATION COMPONENTS
// ---------------------------------------------------------------------------

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.title,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  final String title;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: .06),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: isSelected ? AppColors.primary : AppColors.inkSoft,
                ),
                const SizedBox(width: 6),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected ? AppColors.primary : AppColors.inkSoft,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DayRailCell extends StatelessWidget {
  const _DayRailCell({
    required this.weekday,
    required this.dayNumber,
    required this.isSelected,
    required this.isToday,
    required this.hasSession,
    required this.onTap,
  });

  final String weekday;
  final String dayNumber;
  final bool isSelected;
  final bool isToday;
  final bool hasSession;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 56,
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.primary
              : isToday
                  ? AppColors.primaryTint
                  : AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? AppColors.primary
                : isToday
                    ? AppColors.primary.withValues(alpha: .3)
                    : AppColors.hairline,
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                weekday,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: isSelected
                      ? Colors.white.withValues(alpha: .85)
                      : AppColors.inkSoft,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                dayNumber,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: isSelected
                      ? Colors.white
                      : isToday
                          ? AppColors.primary
                          : AppColors.ink,
                ),
              ),
              const SizedBox(height: 3),
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: hasSession
                      ? (isSelected ? Colors.white : AppColors.primary)
                      : Colors.transparent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryColumn extends StatelessWidget {
  const _SummaryColumn({
    required this.value,
    required this.label,
    required this.color,
  });

  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.inkSoft,
            ),
          ),
        ],
      ),
    );
  }
}

class _TimelineItem {
  const _TimelineItem._({
    this.booking,
    this.groupClass,
    required this.startMillis,
    required this.localDate,
  });

  factory _TimelineItem.coaching({
    required Booking booking,
    required int startMillis,
    required DateTime localDate,
  }) =>
      _TimelineItem._(
        booking: booking,
        startMillis: startMillis,
        localDate: localDate,
      );

  factory _TimelineItem.groupClass({
    required CoachGroupClass groupClass,
    required int startMillis,
    required DateTime localDate,
  }) =>
      _TimelineItem._(
        groupClass: groupClass,
        startMillis: startMillis,
        localDate: localDate,
      );

  final Booking? booking;
  final CoachGroupClass? groupClass;
  final int startMillis;
  final DateTime localDate;
}

String _stripTimeZoneSuffix(String label) =>
    label.replaceAll(RegExp(r'\s*(?:GMT[+-]\d+|MYT|UTC[+-]\d+)\b'), '').trim();

String _formatClock24(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String _formatMillisClock24(int millis) {
  final d = DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true)
      .add(const Duration(hours: 8));
  return _formatClock24(d);
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({
    required this.startTime,
    required this.endTime,
    required this.accentColor,
    required this.isLowEmphasis,
    required this.isHighlighted,
    required this.isLast,
    required this.card,
  });

  final String startTime;
  final String endTime;
  final Color accentColor;
  final bool isLowEmphasis;
  final bool isHighlighted;
  final bool isLast;
  final Widget card;

  @override
  Widget build(BuildContext context) {
    final dotColor =
        isLowEmphasis ? AppColors.inkSoft.withValues(alpha: .45) : accentColor;
    final startColor = isLowEmphasis
        ? AppColors.inkSoft
        : (isHighlighted ? accentColor : AppColors.ink);

    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 4 : 10),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 54,
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        startTime,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: startColor,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        endTime,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.inkSoft
                              .withValues(alpha: isLowEmphasis ? .75 : 1),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: 22,
              child: Column(
                children: [
                  const SizedBox(height: 17),
                  Container(
                    width: isHighlighted ? 10 : 8,
                    height: isHighlighted ? 10 : 8,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                      border: isHighlighted
                          ? Border.all(
                              color: accentColor.withValues(alpha: .3),
                              width: 2.5,
                            )
                          : null,
                    ),
                  ),
                  if (!isLast)
                    Expanded(
                      child: Container(
                        width: 1.5,
                        margin: const EdgeInsets.only(top: 4),
                        color: AppColors.hairline,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(child: card),
          ],
        ),
      ),
    );
  }
}

class _TimelineSessionRow extends StatelessWidget {
  const _TimelineSessionRow({
    required this.booking,
    this.record,
    required this.serverNowMillis,
    this.statusLabel,
    this.isNextUp = false,
    this.isLast = false,
    required this.onTap,
    this.onMessage,
    this.onNotes,
    this.onCancel,
  });

  final Booking booking;
  final PersistedBookingRecord? record;
  final int serverNowMillis;
  final String? statusLabel;
  final bool isNextUp;
  final bool isLast;
  final VoidCallback onTap;
  final VoidCallback? onMessage;
  final VoidCallback? onNotes;
  final VoidCallback? onCancel;

  CoachSessionPhase get _phase => coachSessionPhase(booking,
      record: record, serverNowMillis: serverNowMillis);
  bool get _isInProgress => _phase == CoachSessionPhase.inProgress;
  bool get _canCancel => _phase.canCancel;
  bool get _isLowEmphasis => const {
        CoachSessionPhase.cancelled,
        CoachSessionPhase.refunded,
        CoachSessionPhase.expired,
        CoachSessionPhase.holdElapsed,
      }.contains(_phase);

  @override
  Widget build(BuildContext context) {
    final badgeColor = _phase.color;
    final statusText = _phase.label;

    final start = booking.start;
    final end = start.add(Duration(minutes: booking.durationMin));
    final startStr = record == null
        ? _formatClock24(start)
        : _stripTimeZoneSuffix(record!.startLabel);
    final endStr = record == null
        ? _formatClock24(end)
        : _stripTimeZoneSuffix(record!.endLabel);

    final displayName =
        booking.memberName.isNotEmpty && booking.memberName != '-'
            ? booking.memberName
            : (record?.memberDisplayName ?? 'Member');
    final resolvedBranch = resolveBranchLocation(
      record?.branchId ?? booking.branch,
    );

    final startMillis =
        record?.startAtMillis ?? booking.start.millisecondsSinceEpoch;
    final diffMinutes = ((startMillis - serverNowMillis) / 60000).round();
    final nextUpHint = _isInProgress
        ? 'Now'
        : diffMinutes <= 0
            ? 'Starting'
            : diffMinutes < 60
                ? 'In ${diffMinutes}m'
                : null;

    final emphasized = isNextUp || _isInProgress;
    final accentBarColor = _isLowEmphasis
        ? AppColors.inkSoft.withValues(alpha: .35)
        : AppColors.primary;

    return _TimelineRow(
      startTime: startStr,
      endTime: endStr,
      accentColor: AppColors.primary,
      isLowEmphasis: _isLowEmphasis,
      isHighlighted: emphasized && !_isLowEmphasis,
      isLast: isLast,
      card: Material(
        color: _isLowEmphasis ? AppColors.surfaceAlt : AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: emphasized && !_isLowEmphasis
                ? AppColors.primary.withValues(alpha: .45)
                : AppColors.hairline,
            width: emphasized && !_isLowEmphasis ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 4, color: accentBarColor),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 1. Type tag + Next Up + Status
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _TypeTag(
                              label: 'Coaching',
                              color: _isLowEmphasis
                                  ? AppColors.inkSoft
                                  : AppColors.primary,
                              background: _isLowEmphasis
                                  ? AppColors.surface
                                  : AppColors.primaryTint,
                            ),
                            if (emphasized && !_isLowEmphasis)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 2.5),
                                decoration: BoxDecoration(
                                  color: AppColors.primary,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  _isInProgress
                                      ? 'ACTIVE'
                                      : (nextUpHint != null
                                          ? 'NEXT UP · $nextUpHint'
                                          : 'NEXT UP'),
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                    letterSpacing: .3,
                                  ),
                                ),
                              ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 2.5),
                              decoration: BoxDecoration(
                                color: _isLowEmphasis
                                    ? AppColors.surface
                                    : badgeColor.withValues(alpha: .12),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                statusText,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: _isLowEmphasis
                                      ? AppColors.inkSoft
                                      : badgeColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 7),
                        // 2. Member name (second visual priority)
                        Text(
                          displayName,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: _isLowEmphasis
                                ? AppColors.inkSoft
                                : AppColors.ink,
                            decoration: _phase == CoachSessionPhase.cancelled ||
                                    _phase == CoachSessionPhase.refunded
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 3),
                        // 3. Location & duration
                        Text(
                          '$resolvedBranch · ${booking.durationMin}m',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.inkSoft,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 8),
                        // 4. Compact actions
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (_phase.canOpenConversation && onMessage != null)
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 32),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 0),
                                  visualDensity: VisualDensity.compact,
                                  foregroundColor: AppColors.primary,
                                  side: const BorderSide(
                                      color: AppColors.hairline),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                onPressed: onMessage,
                                icon: const Icon(
                                    Icons.chat_bubble_outline_rounded,
                                    size: 14),
                                label: const Text('Message',
                                    style: TextStyle(fontSize: 12)),
                              ),
                            if ((_phase.canWriteNotes || _phase.canViewNotes) &&
                                onNotes != null)
                              if (_phase.canViewNotes)
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, 32),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 0),
                                    visualDensity: VisualDensity.compact,
                                    foregroundColor: AppColors.primary,
                                    side: const BorderSide(
                                        color: AppColors.hairline),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  onPressed: onNotes,
                                  icon: const Icon(Icons.sticky_note_2_outlined,
                                      size: 14),
                                  label: const Text('View notes',
                                      style: TextStyle(fontSize: 12)),
                                )
                              else
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    minimumSize: const Size(0, 32),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 0),
                                    visualDensity: VisualDensity.compact,
                                    backgroundColor: AppColors.primary,
                                    foregroundColor: Colors.white,
                                    elevation: 0,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  onPressed: onNotes,
                                  icon: const Icon(Icons.edit_note_rounded,
                                      size: 14),
                                  label: const Text('Write notes',
                                      style: TextStyle(fontSize: 12)),
                                ),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 32),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 0),
                                visualDensity: VisualDensity.compact,
                                foregroundColor: AppColors.inkSoft,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              onPressed: onTap,
                              icon: const Icon(Icons.info_outline_rounded,
                                  size: 14),
                              label: const Text('Details',
                                  style: TextStyle(fontSize: 12)),
                            ),
                            if (_canCancel && onCancel != null)
                              IconButton(
                                tooltip: 'Cancel session',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(
                                  Icons.cancel_outlined,
                                  size: 19,
                                  color: AppColors.danger,
                                ),
                                onPressed: onCancel,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TimelineGroupClassRow extends StatelessWidget {
  const _TimelineGroupClassRow({
    required this.groupClass,
    required this.serverNowMillis,
    this.isLast = false,
    this.onTap,
  });

  final CoachGroupClass groupClass;
  final int serverNowMillis;
  final bool isLast;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final label = groupClass.label(serverNowMillis);
    final isCancelled = label == 'Cancelled';
    final isInProgress = label == 'In progress';
    final statusColor = switch (label) {
      'Cancelled' => AppColors.inkSoft,
      'Completed' => AppColors.success,
      'In progress' => _groupClassOrange,
      _ => _groupClassOrange,
    };

    final startStr = _formatMillisClock24(groupClass.startAtMillis);
    final endStr = _formatMillisClock24(groupClass.endAtMillis);
    final accentBarColor = isCancelled
        ? AppColors.inkSoft.withValues(alpha: .35)
        : _groupClassOrange;

    final cardContent = IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(width: 4, color: accentBarColor),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _TypeTag(
                              label: 'Group Class',
                              color: isCancelled
                                  ? AppColors.inkSoft
                                  : _groupClassOrange,
                              background: isCancelled
                                  ? AppColors.surface
                                  : _groupClassOrangeTint,
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 2.5),
                              decoration: BoxDecoration(
                                color: isCancelled
                                    ? AppColors.surface
                                    : statusColor.withValues(alpha: .12),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                label,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: statusColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (onTap != null)
                        const Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: AppColors.inkSoft,
                        ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Text(
                    groupClass.title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: isCancelled ? AppColors.inkSoft : AppColors.ink,
                      decoration:
                          isCancelled ? TextDecoration.lineThrough : null,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${groupClass.branchName} · ${groupClass.venue}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.inkSoft,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (groupClass.registered != null &&
                      groupClass.capacity != null) ...[
                    const SizedBox(height: 5),
                    Text(
                      '${groupClass.category} · ${groupClass.registered}/${groupClass.capacity} registered',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.inkSoft,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );

    return _TimelineRow(
      startTime: startStr,
      endTime: endStr,
      accentColor: _groupClassOrange,
      isLowEmphasis: isCancelled,
      isHighlighted: isInProgress && !isCancelled,
      isLast: isLast,
      card: Material(
        color: isCancelled ? AppColors.surfaceAlt : AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: isInProgress && !isCancelled
                ? _groupClassOrange.withValues(alpha: .45)
                : AppColors.hairline,
            width: isInProgress && !isCancelled ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: onTap == null
            ? cardContent
            : InkWell(onTap: onTap, child: cardContent),
      ),
    );
  }
}

class _TypeTag extends StatelessWidget {
  const _TypeTag({
    required this.label,
    required this.color,
    required this.background,
  });

  final String label;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      );
}

// ---------------------------------------------------------------------------
// PUBLIC CLIENT STATS HELPER
// ---------------------------------------------------------------------------

/// Client statistics snapshot model used by Coach Session Details and Roster.
class ClientStats {
  const ClientStats({
    required this.sessionsTogether,
    required this.completed,
    required this.cancelled,
    required this.revenue,
    required this.clientSince,
    required this.mostRecentNote,
  });

  final int sessionsTogether;
  final int completed;
  final int cancelled;
  final double revenue;
  final DateTime clientSince;
  final String? mostRecentNote;

  factory ClientStats.of(
    BuildContext context,
    String memberName, {
    List<Booking>? persistedList,
  }) {
    if (persistedList != null) {
      final forMember = persistedList
          .where((b) => b.memberName == memberName)
          .toList()
        ..sort((a, b) => a.start.compareTo(b.start));
      final completedList =
          forMember.where((b) => b.status == BookingStatus.completed).toList();
      final cancelledList =
          forMember.where((b) => b.status == BookingStatus.cancelled).toList();
      final notesList = forMember
          .where((b) => b.notes != null && b.notes!.trim().isNotEmpty)
          .toList()
        ..sort((a, b) => b.start.compareTo(a.start));

      return ClientStats(
        sessionsTogether: forMember.length,
        completed: completedList.length,
        cancelled: cancelledList.length,
        revenue: completedList.fold(0.0, (sum, b) => sum + b.fee),
        clientSince:
            forMember.isNotEmpty ? forMember.first.start : DateTime.now(),
        mostRecentNote: notesList.isEmpty ? null : notesList.first.notes,
      );
    }

    try {
      final bookings = context
          .read<BookingRepository>()
          .coachRoster
          .where((b) => b.memberName == memberName)
          .toList()
        ..sort((a, b) => a.start.compareTo(b.start));
      final completed =
          bookings.where((b) => b.status == BookingStatus.completed).toList();
      final withNotes = [...completed]
        ..sort((a, b) => b.start.compareTo(a.start));

      return ClientStats(
        sessionsTogether: bookings.length,
        completed: completed.length,
        cancelled:
            bookings.where((b) => b.status == BookingStatus.cancelled).length,
        revenue: completed.fold(0.0, (sum, b) => sum + b.fee),
        clientSince: bookings.isEmpty ? DateTime.now() : bookings.first.start,
        mostRecentNote: withNotes.isEmpty
            ? null
            : withNotes
                .firstWhere((b) => b.notes != null,
                    orElse: () => withNotes.first)
                .notes,
      );
    } catch (_) {
      return ClientStats(
        sessionsTogether: 1,
        completed: 0,
        cancelled: 0,
        revenue: 0.0,
        clientSince: DateTime.now(),
        mostRecentNote: null,
      );
    }
  }
}
