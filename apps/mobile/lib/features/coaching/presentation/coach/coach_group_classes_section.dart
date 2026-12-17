import 'package:flutter/material.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import '../../application/coach_group_classes_controller.dart';
import 'coach_group_class_details_screen.dart';
import 'roster_screen.dart' show CoachDateScope;
import '../shared/booking_status_clock.dart';

class CoachGroupClassesSection extends StatelessWidget {
  const CoachGroupClassesSection(
      {super.key,
      required this.controller,
      required this.day,
      required this.dateScope,
      required this.history,
      required this.query,
      required this.statusFilter,
      required this.nowMillis,
      this.onLoadDetail,
      this.onMarkAttendance});
  final CoachGroupClassesController controller;
  final DateTime day;
  final CoachDateScope dateScope;
  final bool history;
  final String query, statusFilter;
  final int nowMillis;
  final LoadCoachGroupClassDetail? onLoadDetail;
  final MarkCoachGroupClassAttendance? onMarkAttendance;
  bool _matches(CoachGroupClass row, int currentNow) {
    if (row.isHistory(currentNow) != history) return false;
    final label = row.label(currentNow);
    if (statusFilter != 'All' &&
        !(statusFilter == 'Confirmed' && label == 'Upcoming') &&
        statusFilter.toLowerCase() != label.toLowerCase()) {
      return false;
    }
    final q = query.trim().toLowerCase();
    if (q.isNotEmpty &&
        !'${row.title} ${row.category} ${row.branchName} ${row.venue}'
            .toLowerCase()
            .contains(q)) {
      return false;
    }
    if (history || dateScope == CoachDateScope.allDates) return true;
    final d =
        DateTime(row.localStart.year, row.localStart.month, row.localStart.day);
    final anchor = DateTime(day.year, day.month, day.day);
    if (dateScope == CoachDateScope.selectedDay) return d == anchor;
    if (dateScope == CoachDateScope.next7Days) {
      final diff = d.difference(anchor).inDays;
      return diff >= 0 && diff < 7;
    }
    final start = anchor.subtract(Duration(days: anchor.weekday - 1));
    return !d.isBefore(start) && d.isBefore(start.add(const Duration(days: 7)));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (!controller.isCurrent()) return const SizedBox.shrink();
        return BookingStatusClock(
            serverNowMillis: controller.serverNowMillis ?? nowMillis,
            elapsedMillis: controller.serverNowMillis == null
                ? null
                : () => controller.elapsedMillis,
            boundaryMillis: [
              for (final row in controller.rows) ...[
                row.startAtMillis,
                row.endAtMillis
              ]
            ],
            builder: (context, currentNow) =>
                _buildSection(context, currentNow));
      });

  Widget _buildSection(BuildContext context, int currentNow) {
    final rows = controller.rows
        .where((row) => _matches(row, currentNow))
        .toList()
      ..sort((a, b) => history
          ? b.startAtMillis.compareTo(a.startAtMillis)
          : a.startAtMillis.compareTo(b.startAtMillis));
    if (rows.isEmpty && !controller.loading && controller.error == null) {
      return const SizedBox.shrink();
    }
    return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.groups_outlined,
                color: AppColors.primary, size: 22),
            const SizedBox(width: 8),
            Expanded(
                child: Text('Group classes',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700))),
            if (!controller.loading && controller.error == null)
              Text('${rows.length}',
                  style: const TextStyle(color: AppColors.inkSoft)),
            IconButton(
                tooltip: 'Refresh assigned classes',
                onPressed: controller.loading ? null : controller.refresh,
                icon: const Icon(Icons.refresh, size: 20))
          ]),
          if (controller.loading) const LinearProgressIndicator(minHeight: 2),
          if (controller.error != null)
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  const Icon(Icons.info_outline, size: 18),
                  const SizedBox(width: 8),
                  Expanded(child: Text(controller.error!)),
                  TextButton(
                      onPressed: controller.refresh, child: const Text('Retry'))
                ])),
          for (final row in rows)
            _ClassCard(
              row: row,
              label: row.label(currentNow),
              onTap: onLoadDetail == null
                  ? null
                  : () async {
                      final updated = await Navigator.of(context).push<bool>(
                        MaterialPageRoute<bool>(
                          builder: (_) => CoachGroupClassDetailsScreen(
                            initialClass: row,
                            loadDetail: onLoadDetail!,
                            markAttendance: onMarkAttendance,
                            isCurrent: controller.isCurrent,
                            nowMillis: controller.serverNowMillis ?? currentNow,
                          ),
                        ),
                      );
                      if (updated == true && controller.isCurrent()) {
                        await controller.refresh();
                      }
                    },
            ),
        ]));
  }
}

class _ClassCard extends StatelessWidget {
  const _ClassCard({required this.row, required this.label, this.onTap});
  final CoachGroupClass row;
  final String label;
  final VoidCallback? onTap;
  String clock(int millis) {
    final d = DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true)
        .add(const Duration(hours: 8));
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final d = row.localStart;
    const months = [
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
    final color = label == 'Cancelled' ? AppColors.inkSoft : AppColors.primary;
    final content = Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                  Text(label,
                      style:
                          TextStyle(fontWeight: FontWeight.w700, color: color)),
                  Text(row.category,
                      style: const TextStyle(color: AppColors.inkSoft))
                ])),
            if (onTap != null)
              const Icon(Icons.chevron_right_rounded,
                  size: 20, color: AppColors.inkSoft),
          ]),
          const SizedBox(height: 6),
          Text(row.title,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(
              '${d.day} ${months[d.month - 1]} ${d.year} · ${clock(row.startAtMillis)}–${clock(row.endAtMillis)} MYT'),
          const SizedBox(height: 6),
          Text('${row.branchName} · ${row.venue}',
              style: const TextStyle(color: AppColors.inkSoft)),
          const SizedBox(height: 6),
          Text(
              row.registered == null || row.capacity == null
                  ? 'Registration count unavailable'
                  : '${row.registered} / ${row.capacity} registered',
              style: const TextStyle(color: AppColors.inkSoft)),
        ]));
    return Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 4),
        child: Material(
            color: AppColors.surface,
            shape: RoundedRectangleBorder(
                side: const BorderSide(color: AppColors.hairline),
                borderRadius: BorderRadius.circular(16)),
            clipBehavior: Clip.antiAlias,
            child: onTap == null
                ? content
                : InkWell(onTap: onTap, child: content)));
  }
}
