import 'payment_review_repository.dart';

enum TransactionDatePreset {
  today,
  last7Days,
  last30Days,
  thisMonth,
  allDates,
  custom
}

enum TransactionDateBasis { created, paid }

/// UTC instants bounding Malaysia calendar dates; the end is exclusive.
class TransactionDateRange {
  const TransactionDateRange(this.start, this.end);
  final DateTime? start, end;
  factory TransactionDateRange.preset(
      TransactionDatePreset preset, DateTime now) {
    final myt = now.toUtc().add(const Duration(hours: 8));
    final day = DateTime.utc(myt.year, myt.month, myt.day);
    if (preset == TransactionDatePreset.allDates) {
      return const TransactionDateRange(null, null);
    }
    final start = switch (preset) {
      TransactionDatePreset.last7Days => day.subtract(const Duration(days: 6)),
      TransactionDatePreset.last30Days =>
        day.subtract(const Duration(days: 29)),
      TransactionDatePreset.thisMonth => DateTime.utc(myt.year, myt.month),
      _ => day,
    };
    return TransactionDateRange(start.subtract(const Duration(hours: 8)),
        day.add(const Duration(days: 1)).subtract(const Duration(hours: 8)));
  }
  factory TransactionDateRange.calendar(DateTime start, DateTime end) {
    if (DateTime.utc(end.year, end.month, end.day)
        .isBefore(DateTime.utc(start.year, start.month, start.day))) {
      throw ArgumentError('End precedes start');
    }
    return TransactionDateRange(
        DateTime.utc(start.year, start.month, start.day)
            .subtract(const Duration(hours: 8)),
        DateTime.utc(end.year, end.month, end.day + 1)
            .subtract(const Duration(hours: 8)));
  }
  bool contains(Object? value) {
    if (start == null && end == null) return true;
    if (value is! int || value <= 0) return false;
    return (start == null || value >= start!.millisecondsSinceEpoch) &&
        (end == null || value < end!.millisecondsSinceEpoch);
  }
}

String transactionBranch(PaymentReviewRecord r) =>
    r.text('branchName').trim().isNotEmpty && r.text('branchName') != '-'
        ? r.text('branchName')
        : (r.isMembership
            ? 'Organization-wide membership'
            : 'Branch not recorded');

String transactionStatus(PaymentReviewRecord r) {
  if (r.text('refundStatus') == 'completed') return 'Refunded';
  if (r.text('paymentStatus') == 'cleared') return 'Paid & Verified';
  if (r.text('fulfilmentStatus') == 'expired' ||
      r.text('bookingStatus') == 'expired' ||
      r.text('resolutionReason') == 'hold_closed_unpaid' ||
      r.text('invoiceStatus') == 'expired') {
    return 'Expired';
  }
  if (r.text('fulfilmentStatus') == 'failed' ||
      r.text('invoiceStatus') == 'failed') {
    return 'Failed';
  }
  return 'Pending';
}

bool transactionNeedsAttention(PaymentReviewRecord r) =>
    r.needsReview ||
    (!r.refundClosed &&
        const {'uncertain', 'failed', 'pending_review'}
            .contains(r.text('refundStatus')));

String transactionException(PaymentReviewRecord r) =>
    switch (r.text('resolutionReason')) {
      'bill_creation_uncertain' => 'Provider bill creation uncertain',
      'hold_closed_unpaid' => 'Booking hold closed before verification',
      'provider_verified_deleted' => 'Provider bill deleted',
      'member_cancelled' => 'Member cancelled after payment',
      'coach_cancelled' => 'Coach cancelled after payment',
      'member_refund_requested' => 'Member refund request',
      _ => switch (r.text('refundStatus')) {
          'failed' => 'Refund failed — review provider outcome',
          'uncertain' => 'Provider refund result uncertain',
          'pending_review' => 'Refund awaiting Admin review',
          _ => r.reconciliationCategory,
        },
    };

class TransactionQuery {
  TransactionQuery({TransactionDateRange? range})
      : range = range ?? const TransactionDateRange(null, null);
  TransactionDateRange range;
  TransactionDateBasis dateBasis = TransactionDateBasis.created;
  String branch = 'All',
      type = 'All',
      status = 'All',
      provider = 'All',
      search = '';
  bool attentionOnly = false;
  String sort = 'created';
  bool ascending = false;
  List<PaymentReviewRecord> apply(Iterable<PaymentReviewRecord> records) {
    final needle = search.trim().toLowerCase();
    final result = records
        .where((r) =>
            (dateBasis != TransactionDateBasis.paid ||
                (r.data['paymentConfirmedAtMillis'] is int &&
                    (r.data['paymentConfirmedAtMillis'] as int) > 0)) &&
            range.contains(r.data[dateBasis == TransactionDateBasis.created
                ? 'createdAtMillis'
                : 'paymentConfirmedAtMillis']) &&
            (branch == 'All' || branch == transactionBranch(r)) &&
            (type == 'All' || (type == 'Membership') == r.isMembership) &&
            (status == 'All' || status == transactionStatus(r)) &&
            (provider == 'All' ||
                provider.toLowerCase() == r.text('provider')) &&
            (!attentionOnly || transactionNeedsAttention(r)) &&
            (needle.isEmpty ||
                [
                  r.memberDisplay,
                  r.text('memberId'),
                  r.id,
                  r.text('transactionId'),
                  r.text('billId'),
                  r.text('refundReference'),
                  r.text('refundOrderId'),
                  r.businessTitle
                ].any((s) => s.toLowerCase().contains(needle))))
        .toList();
    Object value(PaymentReviewRecord r) => switch (sort) {
          'amount' => r.amountMinor,
          'paid' => r.data['paymentConfirmedAtMillis'] as int? ?? 0,
          'member' => r.memberDisplay.toLowerCase(),
          'branch' => transactionBranch(r).toLowerCase(),
          'status' => transactionStatus(r),
          _ => r.data['createdAtMillis'] as int? ?? 0,
        };
    result.sort((a, b) {
      final av = value(a), bv = value(b);
      final order = av is int && bv is int
          ? av.compareTo(bv)
          : av.toString().compareTo(bv.toString());
      final stable = order == 0 ? a.id.compareTo(b.id) : order;
      return ascending ? stable : -stable;
    });
    return result;
  }
}

class TransactionTotals {
  TransactionTotals(Iterable<PaymentReviewRecord> records) {
    for (final r in records) {
      switch (transactionStatus(r)) {
        case 'Paid & Verified':
          verifiedAmount += r.amountMinor;
          verifiedCount++;
        case 'Pending':
          pendingAmount += r.amountMinor;
          pendingCount++;
        case 'Refunded':
          refundedAmount += r.amountMinor;
          refundedCount++;
      }
      if (transactionNeedsAttention(r)) {
        attentionCount++;
        attentionAmount += r.amountMinor;
      }
    }
  }
  int verifiedAmount = 0,
      verifiedCount = 0,
      pendingAmount = 0,
      pendingCount = 0,
      refundedAmount = 0,
      refundedCount = 0,
      attentionCount = 0,
      attentionAmount = 0;
}

/// Completes all authorized server cursor pages before exposing any totals.
Future<List<PaymentReviewRecord>> loadAllTransactions(
    PaymentReviewRepository repository,
    {required bool Function() isCurrent,
    void Function(int)? onProgress,
    int maxPages = 1000}) async {
  final rows = <PaymentReviewRecord>[];
  final cursors = <String>{}, ids = <String>{};
  String? cursor;
  for (var i = 0; i < maxPages; i++) {
    if (!isCurrent()) throw const PaymentReviewException('permission-denied');
    final page = await repository.load(afterId: cursor);
    if (!isCurrent()) throw const PaymentReviewException('permission-denied');
    for (final r in page.records) {
      if (!ids.add(r.id)) throw const PaymentReviewException('dataset-changed');
      rows.add(r);
    }
    onProgress?.call(rows.length);
    cursor = page.nextAfterId;
    if (cursor == null) return List.unmodifiable(rows);
    if (cursor.isEmpty || !cursors.add(cursor)) {
      throw const PaymentReviewException('dataset-changed');
    }
  }
  throw const PaymentReviewException('report-limit');
}

/// An allowlist, shared with the visible query result. Never exports raw maps.
List<List<Object?>> transactionCsv(List<PaymentReviewRecord> rows) {
  String safe(String value) {
    final normalized = value.replaceAll('\r', '\n');
    return RegExp(r'^\s*[=+@\-\t\r\n]').hasMatch(normalized)
        ? "'$normalized"
        : normalized;
  }

  String timestamp(Object? value) => value is int && value > 0
      ? '${PaymentReviewRecord.formatMalaysiaTimestamp(value)} MYT'
      : '';
  return [
    [
      'Transaction ID',
      'Type',
      'Member',
      'Branch',
      'Currency',
      'Amount',
      'Payment status',
      'Fulfilment status',
      'Booking status',
      'Provider',
      'Provider reference',
      'Refund reference',
      'Refund status',
      'Created (MYT)',
      'Paid / verified (MYT)',
      'Updated (MYT)',
      'Reconciliation reason'
    ],
    for (final r in rows)
      [
        safe(r.text('transactionId').isEmpty ? r.id : r.text('transactionId')),
        r.isMembership ? 'Membership' : 'Coaching',
        safe(r.memberDisplay),
        safe(transactionBranch(r)),
        'MYR',
        (r.amountMinor / 100).toStringAsFixed(2),
        transactionStatus(r),
        r.fulfillmentLifecycleLabel,
        safe(r.text('bookingStatus')),
        safe(r.text('provider')),
        safe(r.text('billId')),
        safe(r.text('refundReference')),
        safe(r.text('refundStatus')),
        timestamp(r.data['createdAtMillis']),
        timestamp(r.data['paymentConfirmedAtMillis']),
        timestamp(r.data['updatedAtMillis']),
        transactionNeedsAttention(r) ? safe(transactionException(r)) : '',
      ],
  ];
}
