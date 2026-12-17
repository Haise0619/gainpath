import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/analytics.dart';
import 'package:gainpath_mobile/features/analytics/domain/weight_trend_report.dart';

MemberMeasurement record(String id, String date, int grams) =>
    MemberMeasurement(
        id: id,
        weightGrams: grams,
        measuredAtMillis: DateTime.parse(date).millisecondsSinceEpoch,
        recordedAtMillis: DateTime.parse(date).millisecondsSinceEpoch);
void main() {
  final now = DateTime.utc(2026, 12, 8, 8);
  test('empty single and flat do not invent changes', () {
    expect(
        WeightTrendReport([], range: WeightTrendRange.all, now: now).averageKg,
        isNull);
    final a = record('a', '2026-12-08T04:00:00Z', 60000);
    final one = WeightTrendReport([a], range: WeightTrendRange.all, now: now);
    expect(one.currentKg, 60);
    expect(one.changeGrams, isNull);
    expect(one.averageKg, 60);
    final flat = WeightTrendReport(
        [a, record('b', '2026-12-08T06:00:00Z', 60000)],
        range: WeightTrendRange.all, now: now);
    expect(flat.changeGrams, 0);
    expect(flat.yMinimum, lessThan(60));
    expect(flat.yMaximum, greaterThan(60));
  });
  test('same-day records retain exact increase decrease and statistics', () {
    final rows = [
      record('b', '2026-12-08T06:00:00Z', 60400),
      record('a', '2026-12-08T04:00:00Z', 60000),
      record('c', '2026-12-08T07:00:00Z', 59800)
    ];
    final r = WeightTrendReport(rows, range: WeightTrendRange.all, now: now);
    expect(r.entries.map((e) => e.id), ['c', 'b', 'a']);
    expect(r.changeGrams, -200);
    expect(r.highestKg, 60.4);
    expect(r.lowestKg, 59.8);
    expect(r.averageKg, closeTo(60.0666667, 0.00001));
    expect(r.axisStart.year, 2026);
    expect(r.axisEnd.year, 2026);
    expect(
        WeightTrendReport(rows.take(2), range: WeightTrendRange.all, now: now)
            .changeGrams,
        400);
  });
  test('7D includes MYT midnight boundary and excludes future', () {
    final r = WeightTrendReport([
      record('in', '2026-12-01T16:00:00Z', 60000),
      record('out', '2026-12-01T15:59:59Z', 61000),
      record('future', '2026-12-09T00:00:00Z', 62000)
    ], range: WeightTrendRange.week, now: now);
    expect(r.entries.map((e) => e.id), ['in']);
  });
  test('month and quarter cross years and clamp month end', () {
    final rows = [
      record('jan', '2027-01-01T00:00:00Z', 60000),
      record('dec', '2026-12-10T00:00:00Z', 61000),
      record('oct', '2026-10-10T00:00:00Z', 62000),
      record('old', '2026-09-10T00:00:00Z', 63000)
    ];
    expect(
        WeightTrendReport(rows,
                range: WeightTrendRange.month, now: DateTime.utc(2027, 1, 8))
            .entries
            .map((e) => e.id),
        ['jan', 'dec']);
    expect(
        WeightTrendReport(rows,
                range: WeightTrendRange.quarter, now: DateTime.utc(2027, 1, 8))
            .entries
            .map((e) => e.id),
        ['jan', 'dec', 'oct']);
    expect(
        WeightTrendReport([record('feb', '2027-02-28T00:00:00Z', 60000)],
                range: WeightTrendRange.month, now: DateTime.utc(2027, 3, 31))
            .entries,
        hasLength(1));
  });
  test('empty selected range and All use actual MYT dates', () {
    final old = record('old', '2025-12-31T16:30:00Z', 60000);
    expect(
        WeightTrendReport([old], range: WeightTrendRange.week, now: now)
            .entries,
        isEmpty);
    final r = WeightTrendReport(
        [old, record('new', '2026-01-01T18:30:00Z', 61000)],
        range: WeightTrendRange.all, now: now);
    expect(r.axisStart.millisecondsSinceEpoch, old.measuredAtMillis);
    expect(measurementMyt(r.axisStart.millisecondsSinceEpoch).year, 2026);
    expect(measurementMyt(r.axisEnd.millisecondsSinceEpoch).year, 2026);
  });
}
