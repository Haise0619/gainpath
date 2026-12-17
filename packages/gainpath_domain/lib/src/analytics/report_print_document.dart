/// Immutable, platform-neutral content for a report's print layout.
class ReportPrintDocument {
  ReportPrintDocument(
      {required this.title,
      required this.subject,
      required this.generatedAt,
      required this.timeZone,
      required Iterable<ReportPrintFact> scope,
      required Iterable<ReportPrintFact> metrics,
      required Iterable<ReportPrintSection> sections})
      : scope = List.unmodifiable(scope),
        metrics = List.unmodifiable(metrics),
        sections = List.unmodifiable(sections);
  final String title, subject, generatedAt, timeZone;
  final List<ReportPrintFact> scope, metrics;
  final List<ReportPrintSection> sections;
  Map<String, Object> toJson() => {
        'schemaVersion': 1,
        'title': title,
        'subject': subject,
        'generatedAt': generatedAt,
        'timeZone': timeZone,
        'scope': scope.map((x) => x.toJson()).toList(),
        'metrics': metrics.map((x) => x.toJson()).toList(),
        'sections': sections.map((x) => x.toJson()).toList()
      };
}

class ReportPrintFact {
  const ReportPrintFact(this.label, this.value);
  final String label, value;
  Map<String, String> toJson() => {'label': label, 'value': value};
}

class ReportPrintSection {
  ReportPrintSection(
      {required this.title,
      Iterable<String> paragraphs = const [],
      Iterable<String> columns = const [],
      Iterable<List<String>> rows = const [],
      Iterable<double> weights = const [],
      Iterable<int> barColumns = const [],
      this.barMaximum})
      : paragraphs = List.unmodifiable(paragraphs),
        columns = List.unmodifiable(columns),
        rows = List.unmodifiable(rows.map((r) => List<String>.unmodifiable(r))),
        weights = List.unmodifiable(weights),
        barColumns = List.unmodifiable(barColumns) {
    if (this.rows.any((r) => r.length != this.columns.length) ||
        this.weights.isNotEmpty &&
            (this.weights.length != this.columns.length ||
                this.weights.any((w) => !w.isFinite || w <= 0)) ||
        this.barColumns.any((c)=>c<0||c>=this.columns.length) ||
        barMaximum!=null&&(!barMaximum!.isFinite||barMaximum!<=0)) {
      throw ArgumentError('Invalid print table shape');
    }
  }
  final String title;
  final List<String> paragraphs, columns;
  final List<List<String>> rows;
  final List<double> weights;
  final List<int> barColumns;
  final double? barMaximum;
  Map<String, Object> toJson() => {
        'title': title,
        'paragraphs': paragraphs,
        'columns': columns,
        'rows': rows,
        'weights': weights,
        'barColumns': barColumns,
        if (barMaximum != null) 'barMaximum': barMaximum!
      };
}
