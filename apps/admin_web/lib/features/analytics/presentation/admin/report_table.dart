import 'package:flutter/material.dart';
import 'package:gainpath_ui/gainpath_ui.dart';

/// Shared presentation only: source rows, sorting callbacks and exports stay owned by reports.
class ReportTable extends StatefulWidget {
  const ReportTable({super.key, required this.table});
  final DataTable table;
  @override
  State<ReportTable> createState() => _ReportTableState();
}

class _ReportTableState extends State<ReportTable> {
  int _page = 0;
  static const _size = 10;
  @override
  void didUpdateWidget(ReportTable old) {
    super.didUpdateWidget(old);
    if (!identical(old.table.rows, widget.table.rows)) _page = 0;
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.table, total = widget.table.rows.length;
    final start = _page * _size;
    final end = (start + _size).clamp(0, total);
    return Container(
      decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border.all(color: AppColors.hairline),
          borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        DataTable(
          columns: [
            for (final column in t.columns)
              DataColumn(
                label: column.label,
                numeric: column.numeric,
                onSort: column.onSort,
                tooltip: column.tooltip ??
                    (column.label is Text
                        ? switch ((column.label as Text).data) {
                            'Review-associated' =>
                              'Receipt value linked to records requiring review; not additional revenue.',
                            'Refunded-associated' =>
                              'Receipt value associated with refunds; not proof of a completed refund transfer.',
                            'Unique Members' =>
                              'Distinct members in this period. Do not add daily counts together.',
                            _ => column.onSort != null
                                ? 'Select to sort this column'
                                : null,
                          }
                        : null),
              )
          ],
          rows: t.rows.sublist(start.clamp(0, total), end),
          sortColumnIndex: t.sortColumnIndex,
          sortAscending: t.sortAscending,
          onSelectAll: t.onSelectAll,
          showCheckboxColumn: t.showCheckboxColumn,
          headingRowColor: const WidgetStatePropertyAll(AppColors.primaryTint),
          headingTextStyle: const TextStyle(
              color: AppColors.ink, fontWeight: FontWeight.w600, fontSize: 13),
          dataTextStyle: const TextStyle(color: AppColors.ink, fontSize: 13),
          dataRowMinHeight: 48,
          dataRowMaxHeight: (t.dataRowMaxHeight ?? 72).clamp(48, double.infinity),
          headingRowHeight: 52,
          columnSpacing: 28,
          horizontalMargin: 20,
          dividerThickness: 0.5,
          dataRowColor: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.hovered)
                  ? AppColors.surfaceAlt
                  : null),
        ),
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(
                  total == 0
                      ? 'No records'
                      : '${start + 1}–$end of $total records',
                  style:
                      const TextStyle(fontSize: 12, color: AppColors.inkSoft)),
              if (total > _size) ...[
                const SizedBox(width: 16),
                IconButton(
                    tooltip: 'Previous records',
                    onPressed:
                        _page == 0 ? null : () => setState(() => _page--),
                    icon: const Icon(Icons.chevron_left)),
                IconButton(
                    tooltip: 'Next records',
                    onPressed:
                        end >= total ? null : () => setState(() => _page++),
                    icon: const Icon(Icons.chevron_right)),
              ],
            ])),
      ]),
    );
  }
}

class ReportDetails extends StatelessWidget {
  const ReportDetails({super.key, required this.count, required this.child});
  final int count;
  final Widget child;
  @override
  Widget build(BuildContext context) => ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        title: Text('View detailed records ($count)',
            style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: const Text(
            'Expand to inspect rows · scroll horizontally for more columns',
            style: TextStyle(fontSize: 12)),
        children: [child],
      );
}
