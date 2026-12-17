import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_domain/gainpath_domain.dart'
    show BookingException, SessionScope;
import 'package:gainpath_mobile/infrastructure/firebase/firebase_app_check_readiness.dart';
import 'package:gainpath_mobile/infrastructure/firebase/firebase_module9_repository.dart';

void main() {
  final timestamp = DateTime.utc(2026, 11, 25, 17).millisecondsSinceEpoch;
  final row = <String, Object?>{
    'bookingId': 'session-1',
    'memberId': 'member',
    'memberName': 'Alex',
    'branchId': 'branch',
    'serviceName': '1-on-1 Consultation',
    'startAtMillis': timestamp,
    'durationMinutes': 60,
    'status': 'refunded',
    'earningState': 'refunded',
    'sessionAmountMinor': 10000,
    'grossMinor': 0,
    'coachMinor': 0,
    'platformMinor': 0,
    'reversedMinor': 8000,
    'eligible': false,
  };
  FirebaseModule9Repository source(
          Future<Map<String, dynamic>> Function(String, Map<String, dynamic>)
              call) =>
      FirebaseModule9Repository(
          scope: SessionScope(userId: 'coach', organizationId: 'org'),
          isCurrent: () => true,
          currentUid: () => 'coach',
          call: call,
          readiness: FirebaseAppCheckReadiness(
              mode: 'production',
              supported: true,
              activate: (_) async {},
              token: () async => 'synthetic'));

  test(
      'history preserves Malaysia day, refunded state and separate session value',
      () async {
    final repo = source((name, payload) async {
      expect(name, 'getCoachPerformanceCommand');
      expect(payload, {
        'schemaVersion': 1,
        'organizationId': 'org',
        'action': 'history',
        'firstLocalDate': '2026-11-01',
        'state': 'refunded',
        'newestFirst': false,
      });
      return {
        'schemaVersion': 1,
        'coachId': 'coach',
        'todayLocalDate': '2026-11-26',
        'records': [row],
      };
    });
    final page = await repo.loadEarningsHistory(
        firstDate: '2026-11-01',
        state: CoachEarningState.refunded,
        newestFirst: false);
    final session = page.records.single;
    expect(session.sessionAmountMinor, 10000);
    expect(session.coachMinor, 0);
    expect(session.earningState, CoachEarningState.refunded);
    expect(coachMalaysiaDate(session.booking.start.millisecondsSinceEpoch),
        '2026-11-26');
  });

  test('inconsistent review counts and foreign report identity fail closed',
      () async {
    var coachId = 'other';
    final repo = source((_, __) async => {
          'schemaVersion': 1,
          'coachId': coachId,
          'reviewCount': 1,
          'averageRating': 5,
          'distribution': [1, 0, 0, 0, 0],
          'records': <Object>[],
        });
    await expectLater(
        repo.loadCoachReviews(), throwsA(isA<BookingException>()));
    coachId = 'coach';
    await expectLater(
        repo.loadCoachReviews(), throwsA(isA<BookingException>()));
  });
}
