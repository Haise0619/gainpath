import 'entities/booking.dart';
import 'enums/booking_status.dart';
import 'booking_read_contracts.dart' show BookingCursor, PersistedBookingRecord;
import 'booking_wire_validation.dart';
import 'booking_wire_validation.dart' as wire show bookingId;
import 'recommendation_notice.dart';
export 'recommendation_notice.dart';

class CoachSharing {
  const CoachSharing(this.enabled, this.revision);
  final bool enabled;
  final int revision;
}

class MemberNotice {
  const MemberNotice(
      {required this.id,
      required this.title,
      required this.message,
      required this.read,
      required this.createdAt,
      this.bookingId,
      this.groupClassId,
      this.recommendation});
  final String id, title, message;
  final bool read;
  final DateTime createdAt;
  final String? bookingId, groupClassId;
  final RecommendationNotice? recommendation;
}

class NoticePage {
  const NoticePage(this.records, this.nextAfterId);
  final List<MemberNotice> records;
  final String? nextAfterId;
}

class CoachReportSession {
  const CoachReportSession(
      {required this.booking,
      required this.grossMinor,
      required this.coachMinor,
      required this.platformMinor,
      required this.reversedMinor,
      required this.eligible,
      this.memberId,
      this.rawStatus,
      this.serviceName = '1-on-1 Consultation',
      this.sessionAmountMinor,
      this.earningState = CoachEarningState.notEligible});
  final Booking booking;
  final int grossMinor, coachMinor, platformMinor, reversedMinor;
  final bool eligible;
  final String? memberId, rawStatus;
  final String serviceName;
  final int? sessionAmountMinor;
  final CoachEarningState earningState;

  factory CoachReportSession.fromJson(Map<String, dynamic> data,
      {required String coachId, bool requireHistoryFields = false}) {
    final rawStatus = data['status'];
    final status = switch (rawStatus) {
      'pending_hold' => BookingStatus.pending,
      'confirmed' => BookingStatus.confirmed,
      'completed' => BookingStatus.completed,
      'cancelled' || 'expired' || 'refunded' => BookingStatus.cancelled,
      _ => invalidBookingData(),
    };
    final eligible = data['eligible'];
    if (eligible is! bool) invalidBookingData();
    final state = data['earningState'];
    final earningState = state == null && !requireHistoryFields
        ? (eligible
            ? CoachEarningState.confirmed
            : switch (rawStatus) {
                'pending_hold' => CoachEarningState.pendingPayment,
                'cancelled' || 'expired' => CoachEarningState.cancelled,
                'refunded' => CoachEarningState.refunded,
                _ => CoachEarningState.notEligible,
              })
        : CoachEarningState.values.firstWhere(
            (entry) => entry.wireValue == state,
            orElse: invalidBookingData);
    final coachMinor = bookingInt(data['coachMinor'], min: 0);
    final grossMinor = bookingInt(data['grossMinor'], min: 0);
    final platformMinor =
        bookingInt(data['platformMinor'], min: -bookingMaximumMillis);
    if ((earningState == CoachEarningState.confirmed) != eligible ||
        (eligible && rawStatus != 'completed') ||
        (!eligible &&
            (coachMinor != 0 || grossMinor != 0 || platformMinor != 0))) {
      invalidBookingData();
    }
    return CoachReportSession(
      booking: Booking(
        id: bookingId(data['bookingId']),
        coachId: coachId,
        coachName: 'Coach',
        memberName: bookingText(data['memberName'], max: 120),
        start: DateTime.fromMillisecondsSinceEpoch(
            bookingInt(data['startAtMillis']),
            isUtc: true),
        durationMin: bookingDuration(data['durationMinutes']),
        branch: bookingId(data['branchId']),
        status: status,
        fee: coachMinor / 100,
      ),
      memberId: data['memberId'] == null && !requireHistoryFields
          ? null
          : bookingId(data['memberId']),
      rawStatus: rawStatus as String,
      serviceName: data['serviceName'] == null && !requireHistoryFields
          ? '1-on-1 Consultation'
          : bookingText(data['serviceName']),
      sessionAmountMinor: data['sessionAmountMinor'] == null
          ? null
          : bookingInt(data['sessionAmountMinor'], min: 0),
      earningState: earningState,
      grossMinor: grossMinor,
      coachMinor: coachMinor,
      platformMinor: platformMinor,
      reversedMinor: bookingInt(data['reversedMinor'], min: 0),
      eligible: eligible,
    );
  }
}

enum CoachEarningState {
  confirmed('confirmed', 'Confirmed earnings'),
  pendingPayment('pending_payment', 'Awaiting payment'),
  paymentReview('payment_review', 'Payment review'),
  cancelled('cancelled', 'Cancelled'),
  refunded('refunded', 'Refunded'),
  notEligible('not_eligible', 'Not eligible');

  const CoachEarningState(this.wireValue, this.label);
  final String wireValue, label;
}

/// Calendar components for Asia/Kuala_Lumpur, independent of device timezone.
DateTime coachMalaysiaTime(int millisecondsSinceEpoch) =>
    DateTime.fromMillisecondsSinceEpoch(millisecondsSinceEpoch, isUtc: true)
        .add(const Duration(hours: 8));

String coachMalaysiaDate(int millisecondsSinceEpoch) =>
    coachMalaysiaTime(millisecondsSinceEpoch)
        .toIso8601String()
        .substring(0, 10);

class CoachEarningsPage {
  const CoachEarningsPage({
    required this.records,
    required this.todayLocalDate,
    this.nextCursor,
  });

  final List<CoachReportSession> records;
  final String todayLocalDate;
  final BookingCursor? nextCursor;

  factory CoachEarningsPage.fromJson(Map<String, dynamic> data,
      {required String coachId,
      required bool newestFirst,
      BookingCursor? after}) {
    _requireCoachScope(data, coachId);
    final records = bookingList(
        data['records'],
        (value) => CoachReportSession.fromJson(bookingMap(value),
            coachId: coachId, requireHistoryFields: true),
        max: 20);
    final next = data['nextCursor'] == null
        ? null
        : BookingCursor.fromJson(bookingMap(data['nextCursor']));
    var previous = after;
    final seen = <String>{};
    for (final record in records) {
      final key = BookingCursor(
          startAtMillis: record.booking.start.millisecondsSinceEpoch,
          bookingId: record.booking.id);
      if (!seen.add(key.bookingId) ||
          (previous != null &&
              _compareCursor(key, previous, newestFirst) <= 0)) {
        invalidBookingData();
      }
      previous = key;
    }
    if (next != null &&
        ((after != null && _compareCursor(next, after, newestFirst) <= 0) ||
            (previous != null &&
                _compareCursor(next, previous, newestFirst) < 0))) {
      invalidBookingData();
    }
    return CoachEarningsPage(
        records: records,
        todayLocalDate: bookingDate(data['todayLocalDate']),
        nextCursor: next);
  }
}

int _compareCursor(BookingCursor a, BookingCursor b, bool newestFirst) {
  final time = a.startAtMillis.compareTo(b.startAtMillis);
  final order = time == 0 ? a.bookingId.compareTo(b.bookingId) : time;
  return newestFirst ? -order : order;
}

class CoachEarningDetail {
  const CoachEarningDetail({
    required this.session,
    required this.bookingRecord,
    this.paymentStatus,
    this.refundStatus,
    this.collectedMinor,
  });

  final CoachReportSession session;
  final PersistedBookingRecord bookingRecord;
  final String? paymentStatus, refundStatus;
  final int? collectedMinor;

  factory CoachEarningDetail.fromJson(Map<String, dynamic> data,
      {required String coachId,
      required String organizationId,
      required String requestedBookingId}) {
    _requireCoachScope(data, coachId);
    final row = CoachReportSession.fromJson(bookingMap(data['session']),
        coachId: coachId, requireHistoryFields: true);
    final booking =
        PersistedBookingRecord.fromJson(bookingMap(data['booking']));
    if (row.booking.id != requestedBookingId ||
        booking.bookingId != requestedBookingId ||
        booking.organizationId != organizationId ||
        booking.coachId != coachId ||
        booking.memberId != row.memberId ||
        booking.branchId != row.booking.branch ||
        booking.rawStatus != row.rawStatus ||
        booking.startAtMillis != row.booking.start.millisecondsSinceEpoch) {
      invalidBookingData();
    }
    return CoachEarningDetail(
      session: row,
      bookingRecord: booking,
      paymentStatus: data['paymentStatus'] == null
          ? null
          : bookingText(data['paymentStatus'], max: 40),
      refundStatus: data['refundStatus'] == null
          ? null
          : bookingText(data['refundStatus'], max: 40),
      collectedMinor: data['collectedMinor'] == null
          ? null
          : bookingInt(data['collectedMinor'], min: 0),
    );
  }
}

class CoachSessionReview {
  const CoachSessionReview({
    required this.bookingId,
    required this.memberName,
    required this.stars,
    required this.reviewedAtMillis,
    required this.sessionStartAtMillis,
    this.comment,
  });

  final String bookingId, memberName;
  final int stars, reviewedAtMillis, sessionStartAtMillis;
  final String? comment;

  factory CoachSessionReview.fromJson(Map<String, dynamic> data) {
    final comment = data['comment'];
    return CoachSessionReview(
      bookingId: wire.bookingId(data['bookingId']),
      memberName: bookingText(data['memberName'], max: 120),
      stars: bookingInt(data['stars'], max: 5),
      reviewedAtMillis: bookingInt(data['reviewedAtMillis']),
      sessionStartAtMillis: bookingInt(data['sessionStartAtMillis']),
      comment: comment == null || comment == ''
          ? null
          : bookingText(comment, max: 500, multiline: true),
    );
  }
}

class CoachReviewReport {
  const CoachReviewReport({
    required this.records,
    required this.distribution,
    required this.reviewCount,
    required this.averageRating,
  });

  final List<CoachSessionReview> records;
  final List<int> distribution;
  final int reviewCount;
  final double? averageRating;

  factory CoachReviewReport.fromJson(Map<String, dynamic> data,
      {required String coachId}) {
    _requireCoachScope(data, coachId);
    final records = bookingList(data['records'],
        (value) => CoachSessionReview.fromJson(bookingMap(value)),
        max: 2000);
    final distribution = bookingList(
        data['distribution'], (value) => bookingInt(value, min: 0, max: 2000),
        max: 5);
    final reviewCount = bookingInt(data['reviewCount'], min: 0, max: 2000);
    final actualCounts = List.filled(5, 0);
    final seen = <String>{};
    var stars = 0;
    for (final record in records) {
      if (!seen.add(record.bookingId)) invalidBookingData();
      actualCounts[5 - record.stars]++;
      stars += record.stars;
    }
    if (distribution.length != 5 ||
        reviewCount != records.length ||
        List.generate(5, (i) => i)
            .any((i) => distribution[i] != actualCounts[i])) {
      invalidBookingData();
    }
    final average = _parseAverage(data['averageRating'], reviewCount);
    if (average != null && (average - stars / reviewCount).abs() > 0.000001) {
      invalidBookingData();
    }
    return CoachReviewReport(
        records: records,
        distribution: distribution,
        reviewCount: reviewCount,
        averageRating: average);
  }
}

void _requireCoachScope(Map<String, dynamic> data, String coachId) {
  bookingVersion(data['schemaVersion']);
  if (bookingId(data['coachId']) != coachId) invalidBookingData();
}

double? _parseAverage(dynamic value, int count) {
  if (count == 0 && value == null) return null;
  if (count == 0 ||
      value is! num ||
      !value.isFinite ||
      value < 1 ||
      value > 5) {
    invalidBookingData();
  }
  return value.toDouble();
}

abstract interface class CoachEarningsRepository {
  Future<CoachEarningsPage> loadEarningsHistory({
    String? firstDate,
    String? throughDate,
    CoachEarningState? state,
    String? memberId,
    BookingCursor? cursor,
    bool newestFirst = true,
  });
  Future<CoachEarningDetail> loadEarningDetail(String bookingId);
  Future<CoachReviewReport> loadCoachReviews();
}

class CoachReport {
  const CoachReport(
      {required this.firstDate,
      required this.throughDate,
      required this.policyVersion,
      required this.sessions,
      required this.reviewCount,
      required this.averageRating,
      required this.coachBasisPoints,
      required this.grossMinor,
      required this.coachMinor,
      required this.platformMinor,
      required this.reversedMinor});
  final String firstDate, throughDate, policyVersion;
  final List<CoachReportSession> sessions;
  final int reviewCount,
      coachBasisPoints,
      grossMinor,
      coachMinor,
      platformMinor,
      reversedMinor;
  final double? averageRating;

  factory CoachReport.fromJson(Map<String, dynamic> data,
      {required String coachId}) {
    _requireCoachScope(data, coachId);
    if (data['currency'] != 'MYR' || data['environment'] != 'sandbox') {
      invalidBookingData();
    }
    final first = bookingDate(data['firstLocalDate']);
    final through = bookingDate(data['throughLocalDate']);
    if (first.compareTo(through) > 0) invalidBookingData();
    final sessions = bookingList(
        data['sessions'],
        (value) =>
            CoachReportSession.fromJson(bookingMap(value), coachId: coachId),
        max: 2000);
    final reviewCount =
        bookingInt(data['reviewCount'], min: 0, max: sessions.length);
    final seen = <String>{};
    if (sessions.any((row) => !seen.add(row.booking.id))) invalidBookingData();

    int total(String field, int Function(CoachReportSession) get,
        {int min = 0}) {
      final value = bookingInt(data[field], min: min);
      if (sessions.fold(0, (sum, row) => sum + get(row)) != value) {
        invalidBookingData();
      }
      return value;
    }

    return CoachReport(
      firstDate: first,
      throughDate: through,
      policyVersion: bookingText(data['policyVersion']),
      sessions: sessions,
      reviewCount: reviewCount,
      averageRating: _parseAverage(data['averageRating'], reviewCount),
      coachBasisPoints: bookingInt(data['coachBasisPoints'], max: 10000),
      grossMinor: total('grossMinor', (row) => row.grossMinor),
      coachMinor: total('coachMinor', (row) => row.coachMinor),
      platformMinor: total('platformMinor', (row) => row.platformMinor,
          min: -bookingMaximumMillis),
      reversedMinor: total('reversedMinor', (row) => row.reversedMinor),
    );
  }
}

abstract class Module9Repository {
  Stream<void> watchInbox();
  Future<CoachSharing> loadSharing();
  Future<CoachSharing> saveSharing(bool enabled, int expectedRevision);
  Future<NoticePage> loadInbox({String? afterId});
  Future<void> markRead(String id);
  Future<CoachReport> loadPerformance();
}

abstract class BookingChangeSource {
  Stream<void> watchBookingChanges();
}
