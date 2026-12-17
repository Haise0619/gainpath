import 'dart:math' as math;
import 'package:gainpath_domain/analytics.dart';
import 'weight_history_report.dart';

enum WeightTrendRange {
  week('7D'),
  month('1M'),
  quarter('3M'),
  all('All');

  const WeightTrendRange(this.label);
  final String label;
}

/// Display-only projection; all comparisons use actual measurement records.
class WeightTrendReport {
  WeightTrendReport(Iterable<MemberMeasurement> source,
      {required this.range, required DateTime now}) {
    final end = now.toUtc();
    final myt = end.add(const Duration(hours: 8));
    DateTime? start;
    if (range == WeightTrendRange.week) {
      start = DateTime.utc(myt.year, myt.month, myt.day)
          .subtract(const Duration(days: 6, hours: 8));
    } else if (range != WeightTrendRange.all) {
      final months = range == WeightTrendRange.month ? 1 : 3;
      final month = DateTime.utc(myt.year, myt.month - months);
      final lastDay = DateTime.utc(month.year, month.month + 1, 0).day;
      start = DateTime.utc(month.year, month.month, math.min(myt.day, lastDay))
          .subtract(const Duration(hours: 8));
    }
    entries = WeightHistoryReport(source.where((entry) {
      final measured = DateTime.fromMillisecondsSinceEpoch(
          entry.measuredAtMillis,
          isUtc: true);
      return !measured.isAfter(end) &&
          (start == null || !measured.isBefore(start));
    })).entries;
  }
  final WeightTrendRange range;
  late final List<MemberMeasurement> entries;
  double? get currentKg => entries.isEmpty ? null : entries.first.weightKg;
  int? get changeGrams => entries.length < 2
      ? null
      : entries.first.weightGrams - entries.last.weightGrams;
  double? get highestKg =>
      entries.isEmpty ? null : entries.map((e) => e.weightKg).reduce(math.max);
  double? get lowestKg =>
      entries.isEmpty ? null : entries.map((e) => e.weightKg).reduce(math.min);
  double? get averageKg => entries.isEmpty
      ? null
      : entries.fold<int>(0, (sum, e) => sum + e.weightGrams) /
          entries.length /
          1000;
  double get _padding =>
      math.max(0.5, ((highestKg ?? 0) - (lowestKg ?? 0)) * 0.15);
  double get yMinimum => (lowestKg ?? 0) - _padding;
  double get yMaximum => (highestKg ?? 0) + _padding;
  DateTime get axisStart =>
      DateTime.fromMillisecondsSinceEpoch(entries.last.measuredAtMillis,
              isUtc: true)
          .subtract(_timePadding);
  DateTime get axisEnd =>
      DateTime.fromMillisecondsSinceEpoch(entries.first.measuredAtMillis,
              isUtc: true)
          .add(_timePadding);
  Duration get _timePadding {
    final span = entries.first.measuredAtMillis - entries.last.measuredAtMillis;
    return Duration(milliseconds: span == 0 ? 60000 : 0);
  }
}

/// UTC civil-time carrier for MYT chart labels: no dependency on device timezone.
DateTime measurementMyt(int millis) =>
    DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true)
        .add(const Duration(hours: 8));
String measurementMytLabel(int millis) {
  final date = measurementMyt(millis);
  String two(int value) => value.toString().padLeft(2, '0');
  return '${date.day}/${date.month}/${date.year} ${two(date.hour)}:${two(date.minute)} MYT';
}
