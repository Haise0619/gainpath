import 'package:gainpath_domain/analytics.dart';

/// A loaded-history projection. It preserves each record, including same-day entries.
class WeightHistoryReport {
  WeightHistoryReport(Iterable<MemberMeasurement> source) {
    final sorted = source.toList()
      ..sort((a, b) {
        final time = b.measuredAtMillis.compareTo(a.measuredAtMillis);
        if (time != 0) return time;
        final recorded = b.recordedAtMillis.compareTo(a.recordedAtMillis);
        return recorded != 0 ? recorded : b.id.compareTo(a.id);
      });
    entries = List.unmodifiable(sorted);
    changeById = Map.unmodifiable({
      for (var i = 0; i < sorted.length; i++)
        sorted[i].id: i + 1 < sorted.length
            ? sorted[i].weightGrams - sorted[i + 1].weightGrams
            : null
    });
  }
  late final List<MemberMeasurement> entries;
  late final Map<String, int?> changeById;
  int? get previousChangeGrams => entries.length < 2
      ? null
      : entries[0].weightGrams - entries[1].weightGrams;
  int? get periodChangeGrams => entries.length < 2
      ? null
      : entries.first.weightGrams - entries.last.weightGrams;
  static String formatChange(int? grams) => grams == null
      ? '—'
      : '${grams > 0 ? '+' : ''}${(grams / 1000).toStringAsFixed(1)} kg';
}
