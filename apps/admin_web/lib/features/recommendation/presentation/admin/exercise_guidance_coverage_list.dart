import 'package:flutter/material.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import '../../application/exercise_insights.dart';

class ExerciseGuidanceCoverageList extends StatelessWidget {
  const ExerciseGuidanceCoverageList(
      {super.key,
      required this.entries,
      this.unavailable = false,
      this.onOpenCatalog,
      this.framed = true});
  final List<ContentCoverage> entries;
  final bool unavailable;
  final VoidCallback? onOpenCatalog;
  final bool framed;
  @override
  Widget build(BuildContext context) {
    final content =
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (unavailable)
        const Text(
            'Content coverage is unavailable. Retry loading Exercise Insights.')
      else if (entries.isEmpty)
        const Text('No exercises match these filters.')
      else ...[
        for (var i = 0; i < entries.length; i++) ...[
          if (i > 0) const Divider(height: 25),
          _CoverageRow(entries[i], onOpenCatalog: onOpenCatalog),
        ],
      ],
    ]);
    if (unavailable || entries.isEmpty)
      return framed ? Panel(child: content) : content;
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < 720 ||
          MediaQuery.textScalerOf(context).scale(14) > 18)
        return Panel(child: content);
      return Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: AppColors.hairline),
            borderRadius: BorderRadius.circular(16)),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: constraints.maxWidth - 2),
                child: DataTable(
                  headingRowColor:
                      WidgetStateProperty.all(const Color(0xFFEEE7FA)),
                  headingRowHeight: 64,
                  dataRowMinHeight: 88,
                  dataRowMaxHeight: 100,
                  horizontalMargin: 24,
                  columnSpacing: 32,
                  dividerThickness: 0.7,
                  columns: [
                    const DataColumn(label: Text('Exercise')),
                    const DataColumn(label: Text('Category')),
                    const DataColumn(
                        label: Text('Published tutorials'), numeric: true),
                    const DataColumn(label: Text('Tutorial availability')),
                    if (onOpenCatalog != null)
                      const DataColumn(label: Text('Action')),
                  ],
                  rows: [
                    for (final entry in entries)
                      DataRow(cells: [
                        DataCell(Text(entry.name)),
                        DataCell(Text(entry.category,
                            style: const TextStyle(color: AppColors.inkSoft))),
                        DataCell(Text(
                            '${entry.publishedTutorials} published tutorial projection${entry.publishedTutorials == 1 ? '' : 's'}')),
                        DataCell(Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                                color: entry.coverage == 'covered'
                                    ? AppColors.successTint
                                    : AppColors.accentTint,
                                borderRadius: BorderRadius.circular(8)),
                            child: Text(entry.coverageLabel,
                                style: const TextStyle(
                                    color: AppColors.ink, fontSize: 12)))),
                        if (onOpenCatalog != null)
                          DataCell(TextButton.icon(
                              onPressed: onOpenCatalog,
                              icon: const Icon(Icons.open_in_new, size: 15),
                              label: const Text('Open catalog'))),
                      ])
                  ],
                ),
              )),
          Padding(
              padding: const EdgeInsets.all(24),
              child: Text('1–${entries.length} of ${entries.length} records',
                  style: const TextStyle(color: AppColors.inkSoft))),
        ]),
      );
    });
  }
}

class _CoverageRow extends StatelessWidget {
  const _CoverageRow(this.entry, {this.onOpenCatalog});
  final ContentCoverage entry;
  final VoidCallback? onOpenCatalog;
  @override
  Widget build(BuildContext context) {
    final covered = entry.coverage == 'covered';
    final name =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(entry.name, style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 4),
      Text(entry.category, style: const TextStyle(color: AppColors.inkSoft)),
    ]);
    final status = Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
            color: covered ? AppColors.successTint : AppColors.accentTint,
            borderRadius: BorderRadius.circular(8)),
        child: Text(entry.coverageLabel,
            style: const TextStyle(color: AppColors.ink, fontSize: 12)));
    final count = Text(
        '${entry.publishedTutorials} published tutorial projection${entry.publishedTutorials == 1 ? '' : 's'}',
        style: const TextStyle(color: AppColors.inkSoft));
    return LayoutBuilder(
        builder: (context, c) => c.maxWidth >= 720 &&
                MediaQuery.textScalerOf(context).scale(14) <= 18
            ? Row(children: [
                Expanded(flex: 3, child: name),
                const SizedBox(width: 16),
                Expanded(flex: 2, child: count),
                const SizedBox(width: 16),
                Flexible(flex: 2, child: status),
                if (onOpenCatalog != null)
                  TextButton.icon(
                      onPressed: onOpenCatalog,
                      icon: const Icon(Icons.open_in_new, size: 15),
                      label: const Text('Open catalog')),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                name,
                const SizedBox(height: 8),
                count,
                const SizedBox(height: 8),
                status,
                if (onOpenCatalog != null)
                  TextButton.icon(
                      onPressed: onOpenCatalog,
                      icon: const Icon(Icons.open_in_new, size: 15),
                      label: const Text('Open catalog')),
              ]));
  }
}
