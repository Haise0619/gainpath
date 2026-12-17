import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_mobile/features/analytics/application/member_measurements_repository.dart';

class Drafts implements MeasurementDraftStore {
  final values = <String, Map<String, dynamic>>{};
  @override
  Future<Map<String, dynamic>?> read(String key) async => values[key];
  @override
  Future<void> write(String key, Map<String, dynamic>? v) async {
    if (v == null) {
      values.remove(key);
    } else {
      values[key] = v;
    }
  }
}

void main() {
  test('decimal weights are exact and unsupported values rejected', () {
    expect(MemberMeasurementsRepository.parseWeight('72.5'), 72500);
    for (final s in ['34.9', '160.1', 'NaN', '72.55', '']) {
      expect(() => MemberMeasurementsRepository.parseWeight(s),
          throwsFormatException);
    }
  });
  test(
      'failed save survives repository recreation and retries the exact timestamp and request',
      () async {
    final drafts = Drafts();
    final now = DateTime.utc(2026, 12, 4);
    Map<String, dynamic>? sent;
    final first = MemberMeasurementsRepository(
        organizationId: 'gym',
        isCurrent: () => true,
        drafts: drafts,
        clock: () => now,
        newId: () => 'first',
        call: (d) async {
          sent = d;
          throw StateError('offline');
        });
    await expectLater(
        first.save(
            key: 'session1',
            workoutId: 'session1',
            weightGrams: 72500,
            measuredAt: now,
            effort: 7),
        throwsStateError);
    final payload = Map<String, dynamic>.from(sent!);
    final second = MemberMeasurementsRepository(
        organizationId: 'gym',
        isCurrent: () => true,
        drafts: drafts,
        call: (d) async {
          expect(d, payload);
          return {
            'schemaVersion': 1,
            'measurement': {'id': 'first'},
            'checkIn': {'workoutId': 'session1'}
          };
        });
    await second.retry('session1');
    expect(await second.pending('session1'), isNull);
  });
  test('unconfirmed response cannot discard a pending save', () async {
    final drafts = Drafts();
    final r = MemberMeasurementsRepository(
        organizationId: 'gym',
        isCurrent: () => true,
        drafts: drafts,
        newId: () => 'first',
        call: (_) async => {'schemaVersion': 1});
    await expectLater(
        r.save(key: 's', workoutId: 's', effort: 5), throwsFormatException);
    expect(await r.pending('s'), isNotNull);
  });
  test(
      'account change discards delayed response while retaining its scoped pending request',
      () async {
    var current = true;
    final drafts = Drafts();
    final r = MemberMeasurementsRepository(
        organizationId: 'gym',
        isCurrent: () => current,
        drafts: drafts,
        call: (d) async {
          current = false;
          return {
            'schemaVersion': 1,
            'checkIn': {'workoutId': 's'}
          };
        });
    await expectLater(
        r.save(key: 's', workoutId: 's', effort: 5), throwsStateError);
    expect(drafts.values['s'], isNotNull);
  });
  test(
      'history preserves multiple entries on same date and explicit pagination',
      () async {
    final r = MemberMeasurementsRepository(
        organizationId: 'gym',
        isCurrent: () => true,
        drafts: Drafts(),
        call: (d) async => {
              'schemaVersion': 1,
              'measurements': [
                {
                  'id': 'b',
                  'weightGrams': 72500,
                  'measuredAtMillis': 1000,
                  'recordedAtMillis': 2000
                },
                {
                  'id': 'a',
                  'weightGrams': 72400,
                  'measuredAtMillis': 1000,
                  'recordedAtMillis': 2000
                }
              ],
              'nextBefore': {'at': 1000, 'id': 'a'}
            });
    final p = await r.page();
    expect(p.entries.map((e) => e.weightKg), [72.5, 72.4]);
    expect(p.before, {'at': 1000, 'id': 'a'});
  });
}
