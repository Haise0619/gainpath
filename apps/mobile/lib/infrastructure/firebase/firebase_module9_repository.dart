import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_domain/gainpath_domain.dart'
    show SessionScope, BookingException, BookingCursor;
import 'firebase_booking_repository.dart';
import 'firebase_app_check_readiness.dart';

class FirebaseModule9Repository
    implements Module9Repository, CoachEarningsRepository {
  FirebaseModule9Repository(
      {required SessionScope scope,
      required bool Function() isCurrent,
      BookingCallable? call,
      String? Function()? currentUid,
      FirebaseAppCheckReadiness? readiness})
      : _scope = scope,
        _readiness = readiness ?? FirebaseAppCheckReadiness.instance,
        _transport = BookingTransport(
            scope: scope,
            isCurrent: isCurrent,
            call: call,
            currentUid: currentUid);
  final SessionScope _scope;
  final FirebaseAppCheckReadiness _readiness;
  final BookingTransport _transport;
  Future<Map<String, dynamic>> _call(
      String name, Map<String, dynamic> payload) async {
    _transport.check();
    if (!await _readiness.ensureReady(check: _transport.check)) {
      throw const BookingException('app-check-unavailable');
    }
    final data = await _transport.call(name, {
      'schemaVersion': 1,
      'organizationId': _scope.organizationId,
      ...payload
    });
    if (data['schemaVersion'] != 1) {
      throw const BookingException('unsupported-payload');
    }
    return data;
  }

  CoachSharing _sharing(Map<String, dynamic> data) {
    if (data['enabled'] is! bool ||
        data['revision'] is! int ||
        data['revision'] < 0) {
      throw const BookingException('unsupported-payload');
    }
    return CoachSharing(data['enabled'], data['revision']);
  }

  @override
  Stream<void> watchInbox() async* {
    _transport.check();
    if (!await _readiness.ensureReady(check: _transport.check)) {
      throw const BookingException('app-check-unavailable');
    }
    await for (final _ in FirebaseFirestore.instance
        .collection('${_scope.dataRootPath}/notifications')
        .where('recipientId', isEqualTo: _scope.userId)
        .orderBy('createdAtMillis', descending: true)
        .limit(30)
        .snapshots()) {
      _transport.check();
      yield null;
    }
  }

  @override
  Future<CoachSharing> loadSharing() async => _sharing(
      await _call('module9MemberCommandCallable', {'action': 'sharing'}));
  @override
  Future<CoachSharing> saveSharing(bool enabled, int expectedRevision) async =>
      _sharing(await _call('module9MemberCommandCallable', {
        'action': 'sharing',
        'enabled': enabled,
        'expectedRevision': expectedRevision
      }));
  @override
  Future<void> markRead(String id) async {
    await _call('module9MemberCommandCallable',
        {'action': 'readNotification', 'notificationId': id});
  }

  @override
  Future<NoticePage> loadInbox({String? afterId}) async {
    final query = <String, dynamic>{
      'action': 'inbox',
      if (afterId != null) 'afterId': afterId,
    };
    Map<String, dynamic> data;
    try {
      data = await _call('module9MemberCommandCallable', {
        ...query,
        'includeRoutine': true,
      });
    } on BookingException catch (error) {
      if (error.code != 'invalid-argument') rethrow;
      data = await _call('module9MemberCommandCallable', query);
    }
    return parseMemberNoticePage(data, _scope.organizationId);
  }

  Future<T> _performance<T>(Map<String, dynamic> payload,
      T Function(Map<String, dynamic>) parse) async {
    final data = await _call('getCoachPerformanceCommand', payload);
    try {
      return parse(data);
    } on FormatException {
      throw const BookingException('unsupported-payload');
    }
  }

  @override
  Future<CoachReport> loadPerformance() => _performance(
      const {}, (data) => CoachReport.fromJson(data, coachId: _scope.userId));

  @override
  Future<CoachEarningsPage> loadEarningsHistory({
    String? firstDate,
    String? throughDate,
    CoachEarningState? state,
    String? memberId,
    BookingCursor? cursor,
    bool newestFirst = true,
  }) =>
      _performance({
        'action': 'history',
        if (firstDate != null) 'firstLocalDate': firstDate,
        if (throughDate != null) 'throughLocalDate': throughDate,
        if (state != null) 'state': state.wireValue,
        if (memberId != null) 'memberId': memberId,
        if (cursor != null) 'cursor': cursor.toJson(),
        if (!newestFirst) 'newestFirst': false,
      }, (data) {
        final page = CoachEarningsPage.fromJson(data,
            coachId: _scope.userId, newestFirst: newestFirst, after: cursor);
        for (final row in page.records) {
          final day =
              coachMalaysiaDate(row.booking.start.millisecondsSinceEpoch);
          if ((state != null && state != row.earningState) ||
              (memberId != null && row.memberId != memberId) ||
              (firstDate != null && day.compareTo(firstDate) < 0) ||
              (throughDate != null && day.compareTo(throughDate) > 0)) {
            throw const FormatException('Unexpected earnings filter response');
          }
        }
        return page;
      });

  @override
  Future<CoachEarningDetail> loadEarningDetail(String bookingId) =>
      _performance(
          {'action': 'detail', 'bookingId': bookingId},
          (data) => CoachEarningDetail.fromJson(data,
              coachId: _scope.userId,
              organizationId: _scope.organizationId,
              requestedBookingId: bookingId));

  @override
  Future<CoachReviewReport> loadCoachReviews() => _performance(
      const {'action': 'reviews'},
      (data) => CoachReviewReport.fromJson(data, coachId: _scope.userId));
}

/// Legacy notices retain their six fields; recommendation metadata is optional.
MemberNotice parseMemberNotice(Object? raw, String organizationId) {
  if (raw is! Map ||
      raw['id'] is! String ||
      raw['title'] is! String ||
      raw['message'] is! String ||
      raw['read'] is! bool ||
      raw['createdAtMillis'] is! int ||
      (raw['createdAtMillis'] as int) <= 0 ||
      (raw['createdAtMillis'] as int) > 8640000000000000 ||
      (raw['bookingId'] != null && raw['bookingId'] is! String)) {
    throw const FormatException('Invalid Member notice');
  }
  return MemberNotice(
      id: raw['id'] as String,
      title: raw['title'] as String,
      message: raw['message'] as String,
      read: raw['read'] as bool,
      createdAt:
          DateTime.fromMillisecondsSinceEpoch(raw['createdAtMillis'] as int),
      bookingId: raw['bookingId'] as String?,
      groupClassId:
          raw['groupClassId'] is String ? raw['groupClassId'] as String : null,
      recommendation: raw['recommendation'] == null
          ? null
          : RecommendationNotice.parse(raw['recommendation'], organizationId));
}

/// One incompatible notice must not hide other already-authorized server records.
NoticePage parseMemberNoticePage(Map data, String organizationId) {
  if (data['records'] is! List ||
      (data['nextAfterId'] != null && data['nextAfterId'] is! String)) {
    throw const FormatException('Invalid notification page');
  }
  final records = <MemberNotice>[];
  for (final raw in data['records'] as List) {
    try {
      records.add(parseMemberNotice(raw, organizationId));
    } on FormatException {
      /* Server keeps authoritative records; skip only this incompatible projection. */
    }
  }
  return NoticePage(records, data['nextAfterId'] as String?);
}
