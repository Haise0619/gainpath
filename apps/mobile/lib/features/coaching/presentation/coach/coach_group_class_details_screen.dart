import 'dart:math';

import 'package:flutter/material.dart';
import 'package:gainpath_ui/gainpath_ui.dart';

import '../../application/coach_group_classes_controller.dart';
import '../shared/booking_status_clock.dart';

/// Detail, participant roster, and post-class attendance screen for assigned coaches.
class CoachGroupClassDetailsScreen extends StatefulWidget {
  const CoachGroupClassDetailsScreen({
    super.key,
    required this.initialClass,
    required this.loadDetail,
    required this.isCurrent,
    this.markAttendance,
    this.nowMillis,
  });

  final CoachGroupClass initialClass;
  final LoadCoachGroupClassDetail loadDetail;
  final MarkCoachGroupClassAttendance? markAttendance;
  final bool Function() isCurrent;
  final int? nowMillis;

  @override
  State<CoachGroupClassDetailsScreen> createState() =>
      _CoachGroupClassDetailsScreenState();
}

class _CoachGroupClassDetailsScreenState
    extends State<CoachGroupClassDetailsScreen> {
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
    'Dec',
  ];
  static const _weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  CoachGroupClassDetail? _detail;
  bool _loading = true;
  String? _error;
  String? _savingMemberId;
  bool _attendanceUpdated = false;
  int _generation = 0;
  final _elapsed = Stopwatch();
  final _random = Random();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _elapsed.stop();
    super.dispose();
  }

  bool get _active => mounted && widget.isCurrent();

  Future<void> _load() async {
    if (!_active) return;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await widget.loadDetail(widget.initialClass.id);
      if (!_active || generation != _generation) return;
      final parsed = CoachGroupClassDetail.fromJson(raw);
      _elapsed
        ..reset()
        ..start();
      setState(() {
        _detail = parsed;
        _loading = false;
      });
    } catch (_) {
      if (!_active || generation != _generation) return;
      setState(() {
        _loading = false;
        _error = 'Could not load class details. Retry to update.';
      });
    }
  }

  String _nextRequestId(String memberId) =>
      'att-${widget.initialClass.id}-$memberId-${DateTime.now().millisecondsSinceEpoch}-${_random.nextInt(1 << 20)}';

  Future<void> _setAttendance(
      CoachGroupClassParticipant participant, String nextStatus) async {
    final mark = widget.markAttendance;
    if (mark == null || _savingMemberId != null || !_active) return;
    if (participant.status == nextStatus) return;

    setState(() => _savingMemberId = participant.memberId);
    try {
      await mark(
        widget.initialClass.id,
        participant.memberId,
        nextStatus,
        _nextRequestId(participant.memberId),
      );
      if (!_active) return;
      _attendanceUpdated = true;
      setState(() {
        final current = _detail;
        if (current != null) {
          final updatedList = current.participants
              .map((p) => p.memberId == participant.memberId
                  ? p.copyWith(status: nextStatus)
                  : p)
              .toList();
          final attended =
              updatedList.where((p) => p.status == 'Attended').length;
          final absent = updatedList.where((p) => p.status == 'Absent').length;
          _detail = CoachGroupClassDetail(
            summary: current.summary,
            description: current.description,
            difficulty: current.difficulty,
            eligibility: current.eligibility,
            attendedCount: attended,
            absentCount: absent,
            cancellationCount: current.cancellationCount,
            participants: updatedList,
            serverNowMillis: current.serverNowMillis,
          );
        }
        _savingMemberId = null;
      });
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text('${participant.name} marked as $nextStatus.'),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (_) {
      if (!_active) return;
      setState(() => _savingMemberId = null);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('Could not update attendance. Please retry.'),
        ),
      );
    }
  }

  String _formatDate(DateTime d) =>
      '${_weekdays[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]} ${d.year}';

  String _clock(int millis) {
    final d = DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true)
        .add(const Duration(hours: 8));
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  Color _statusColor(String label) => switch (label) {
        'Cancelled' => AppColors.danger,
        'Completed' => AppColors.success,
        'In progress' => AppColors.warning,
        _ => AppColors.primary,
      };

  @override
  Widget build(BuildContext context) {
    final summary = _detail?.summary ?? widget.initialClass;
    final serverNow = _detail?.serverNowMillis ?? widget.nowMillis;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_attendanceUpdated);
      },
      child: BookingStatusClock(
        serverNowMillis: serverNow,
        elapsedMillis: _detail?.serverNowMillis == null
            ? null
            : () => _elapsed.elapsedMilliseconds,
        boundaryMillis: [summary.startAtMillis, summary.endAtMillis],
        builder: (context, currentNow) {
          final label = summary.label(currentNow);
          return Scaffold(
            appBar: AppBar(
              title: const Text('Class details'),
              actions: [
                IconButton(
                  tooltip: 'Refresh class details',
                  onPressed: _loading || _savingMemberId != null ? null : _load,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            body: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
                children: [
                  _buildOverview(context, summary, label),
                  if (_loading && _detail == null) ...[
                    const SizedBox(height: 32),
                    const Center(
                      child: CircularProgressIndicator(
                        semanticsLabel: 'Loading class details',
                      ),
                    ),
                  ] else if (_error != null && _detail == null) ...[
                    const SizedBox(height: 16),
                    _buildErrorPanel(context),
                  ] else if (_detail != null) ...[
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      _buildErrorBanner(context),
                    ],
                    if (_detail!.description.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      _buildDescription(context, _detail!.description),
                    ],
                    const SizedBox(height: 16),
                    _buildParticipantsSection(
                      context,
                      _detail!,
                      isCompleted: label == 'Completed',
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildOverview(
      BuildContext context, CoachGroupClass summary, String label) {
    final color = _statusColor(label);
    final durationMin =
        ((summary.endAtMillis - summary.startAtMillis) / 60000).round();
    final registered = summary.registered;
    final capacity = summary.capacity;
    final ratio = (registered != null && capacity != null && capacity > 0)
        ? (registered / capacity).clamp(0.0, 1.0)
        : null;

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _Pill(
                label: label,
                color: color,
                filled: true,
                showDot: true,
              ),
              _Pill(
                label: summary.category,
                color: AppColors.inkSoft,
              ),
              if (_detail?.difficulty.isNotEmpty == true)
                _Pill(
                  label: _detail!.difficulty,
                  color: AppColors.inkSoft,
                ),
              if (_detail?.eligibility.isNotEmpty == true)
                _Pill(
                  label: _detail!.eligibility,
                  color: AppColors.primary,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            summary.title,
            style: Theme.of(context)
                .textTheme
                .titleLarge
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          _InfoRow(
            icon: Icons.calendar_today_outlined,
            text: _formatDate(summary.localStart),
          ),
          const SizedBox(height: 8),
          _InfoRow(
            icon: Icons.schedule_rounded,
            text:
                '${_clock(summary.startAtMillis)}–${_clock(summary.endAtMillis)} MYT · $durationMin min',
          ),
          const SizedBox(height: 8),
          _InfoRow(
            icon: Icons.location_on_outlined,
            text: '${summary.branchName} · ${summary.venue}',
          ),
          const SizedBox(height: 14),
          const Divider(height: 1, color: AppColors.hairline),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(Icons.groups_outlined,
                  size: 18, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  registered == null || capacity == null
                      ? 'Registration count unavailable'
                      : '$registered / $capacity registered',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          if (ratio != null) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 6,
                backgroundColor: AppColors.surfaceAlt,
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            ),
          ],
          if (_detail != null && label == 'Completed') ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _Pill(
                  label: '${_detail!.attendedCount} Attended',
                  color: AppColors.success,
                  filled: true,
                ),
                _Pill(
                  label: '${_detail!.absentCount} Absent',
                  color: AppColors.danger,
                  filled: true,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDescription(BuildContext context, String description) => Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Eyebrow('About this class'),
            const SizedBox(height: 8),
            Text(
              description,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      );

  Widget _buildErrorPanel(BuildContext context) => Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.cloud_off_outlined, color: AppColors.danger),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _error!,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: _load,
              child: const Text('Retry'),
            ),
          ],
        ),
      );

  Widget _buildErrorBanner(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.danger.withValues(alpha: .08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.danger.withValues(alpha: .25)),
        ),
        child: Row(
          children: [
            const Icon(Icons.info_outline, size: 18, color: AppColors.danger),
            const SizedBox(width: 8),
            Expanded(child: Text(_error!)),
            TextButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );

  Widget _buildParticipantsSection(
    BuildContext context,
    CoachGroupClassDetail detail, {
    required bool isCompleted,
  }) {
    final active = detail.participants
        .where((p) => p.status != 'Cancelled')
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final cancelled = detail.participants
        .where((p) => p.status == 'Cancelled')
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Eyebrow('Participants (${active.length})'),
        const SizedBox(height: 8),
        if (!isCompleted && active.isNotEmpty) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.surfaceAlt,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Row(
              children: [
                Icon(Icons.schedule_outlined,
                    size: 18, color: AppColors.inkSoft),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Attendance marking opens once the class ends.',
                    style: TextStyle(color: AppColors.inkSoft, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (active.isEmpty)
          const Panel(
            child: Row(
              children: [
                Icon(Icons.person_outline_rounded, color: AppColors.inkSoft),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'No active participants registered for this class.',
                    style: TextStyle(color: AppColors.inkSoft),
                  ),
                ),
              ],
            ),
          )
        else
          for (final p in active)
            _ParticipantTile(
              participant: p,
              canMarkAttendance: isCompleted &&
                  widget.markAttendance != null &&
                  (_detail?.canMarkAttendance ?? false),
              saving: _savingMemberId == p.memberId,
              busyAny: _savingMemberId != null,
              onMark: (status) => _setAttendance(p, status),
            ),
        if (cancelled.isNotEmpty) ...[
          const SizedBox(height: 16),
          Eyebrow('Cancelled (${cancelled.length})'),
          const SizedBox(height: 8),
          for (final p in cancelled)
            _ParticipantTile(
              participant: p,
              canMarkAttendance: false,
              saving: false,
              busyAny: false,
              onMark: (_) {},
            ),
        ],
      ],
    );
  }
}

class _ParticipantTile extends StatelessWidget {
  const _ParticipantTile({
    required this.participant,
    required this.canMarkAttendance,
    required this.saving,
    required this.busyAny,
    required this.onMark,
  });

  final CoachGroupClassParticipant participant;
  final bool canMarkAttendance;
  final bool saving;
  final bool busyAny;
  final ValueChanged<String> onMark;

  Color _badgeColor(String status) => switch (status) {
        'Attended' => AppColors.success,
        'Absent' => AppColors.danger,
        'Cancelled' => AppColors.inkSoft,
        _ => AppColors.primary,
      };

  @override
  Widget build(BuildContext context) {
    final initial = participant.name.trim().isEmpty
        ? '?'
        : participant.name.trim().substring(0, 1).toUpperCase();
    final statusColor = _badgeColor(participant.status);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.hairline),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: statusColor.withValues(alpha: .12),
                child: Text(
                  initial,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  participant.name,
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              if (saving)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                _Pill(
                  label: participant.status,
                  color: statusColor,
                  filled: true,
                ),
            ],
          ),
          if (canMarkAttendance) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _AttendanceButton(
                  label: 'Attended',
                  icon: Icons.check_circle_outline_rounded,
                  selected: participant.status == 'Attended',
                  activeColor: AppColors.success,
                  enabled: !busyAny,
                  onPressed: () => onMark('Attended'),
                ),
                _AttendanceButton(
                  label: 'Absent',
                  icon: Icons.cancel_outlined,
                  selected: participant.status == 'Absent',
                  activeColor: AppColors.danger,
                  enabled: !busyAny,
                  onPressed: () => onMark('Absent'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _AttendanceButton extends StatelessWidget {
  const _AttendanceButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.activeColor,
    required this.enabled,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final Color activeColor;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: enabled ? onPressed : null,
      icon: Icon(
        icon,
        size: 18,
        color: selected ? Colors.white : activeColor,
      ),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: selected ? Colors.white : activeColor,
        backgroundColor: selected ? activeColor : Colors.transparent,
        side: BorderSide(
          color: selected ? activeColor : activeColor.withValues(alpha: .45),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppColors.inkSoft),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      );
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.color,
    this.filled = false,
    this.showDot = false,
  });

  final String label;
  final Color color;
  final bool filled;
  final bool showDot;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: filled ? color.withValues(alpha: .12) : AppColors.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showDot) ...[
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      );
}
