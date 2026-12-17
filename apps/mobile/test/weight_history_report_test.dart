import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/analytics.dart';
import 'package:gainpath_mobile/features/analytics/domain/weight_history_report.dart';

MemberMeasurement row(String id, int weight, int measured) => MemberMeasurement(
    id: id,
    weightGrams: weight,
    measuredAtMillis: measured,
    recordedAtMillis: measured + 1);
void main() {
  test('empty and one record have no fabricated change', () {
    expect(WeightHistoryReport([]).periodChangeGrams, isNull);
    expect(
        WeightHistoryReport([row('a', 72000, 1)]).previousChangeGrams, isNull);
  });
  test('all same-day records retained and changes use exact grams', () {
    final r = WeightHistoryReport(
        [row('a', 72500, 1), row('c', 72400, 3), row('b', 72100, 2)]);
    expect(r.entries.map((e) => e.id), ['c', 'b', 'a']);
    expect(r.previousChangeGrams, 300);
    expect(r.periodChangeGrams, -100);
    expect(r.changeById['a'], isNull);
    expect(r.changeById['b'], -400);
  });
  test('same timestamp records are retained with deterministic ordering', () {
    final r = WeightHistoryReport([row('a', 72000, 1), row('b', 72100, 1)]);
    expect(r.entries.length, 2);
    expect(r.entries.first.id, 'b');
  });
  test('report does not mutate caller list and preserves flat weight', () {
    final source = [row('a', 72000, 1), row('b', 72000, 2)];
    final r = WeightHistoryReport(source);
    expect(source.first.id, 'a');
    expect(r.periodChangeGrams, 0);
    expect(() => r.entries.clear(), throwsUnsupportedError);
  });
}
