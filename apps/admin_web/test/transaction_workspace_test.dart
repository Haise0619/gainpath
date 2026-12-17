import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_admin_web/features/membership/payment_review_repository.dart';
import 'package:gainpath_admin_web/features/membership/transaction_workspace_data.dart';
import 'package:gainpath_admin_web/features/membership/presentation/admin/transaction_workspace.dart';
import 'package:gainpath_admin_web/features/membership/presentation/admin/refunds_screen.dart';

PaymentReviewRecord record(String id,
        {String branch = 'North',
        String payment = 'cleared',
        String fulfilment = 'confirmed',
        String refund = '',
        int amount = 1000,
        String kind = '',
        String member = 'Member',
        int? created,
        int? paid}) =>
    PaymentReviewRecord({
      'bookingId': id,
      'memberId': 'member-$id',
      'memberDisplayName': member,
      'branchName': branch,
      'kind': kind,
      'provider': 'xendit',
      'billId': 'bill-$id',
      'amountMinor': amount,
      'currency': 'MYR',
      'paymentStatus': payment,
      'fulfilmentStatus': fulfilment,
      if (refund.isNotEmpty) 'refundStatus': refund,
      'createdAtMillis': created ?? DateTime.now().millisecondsSinceEpoch,
      if (paid != null) 'paymentConfirmedAtMillis': paid,
    });

class Repository implements PaymentReviewRepository {
  List<PaymentReviewRecord> rows = [];
  final cursors = <String?>[];
  int actions = 0;
  bool repeat = false, fail = false;
  @override
  Future<PaymentReviewPage> load({String? afterId}) async {
    cursors.add(afterId);
    if (fail) throw StateError('offline');
    if (repeat) return const PaymentReviewPage([], nextAfterId: 'loop');
    final offset = afterId == null ? 0 : int.parse(afterId);
    final page = rows.skip(offset).take(20).toList();
    return PaymentReviewPage(page,
        nextAfterId: offset + 20 < rows.length ? '${offset + 20}' : null);
  }

  @override
  Future<PaymentReviewDetail> detail(String bookingId) async =>
      PaymentReviewDetail(rows.firstWhere((r) => r.id == bookingId), events: [
        {
          'event': 'provider_paid',
          'atMillis': DateTime.now().millisecondsSinceEpoch
        },
      ]);
  @override
  Future<PaymentReviewDetail> manage(String bookingId, String action,
      {required String requestId,
      String? reason,
      String? billId,
      String? refundOrderId}) async {
    actions++;
    return detail(bookingId);
  }
}

void main() {
  test('sorting is stable and completed hold expiry is not active pending', () {
    final rows = [record('b', amount: 200), record('a', amount: 100), record('c', amount: 200)];
    final query = TransactionQuery()..sort = 'amount'..ascending = true;
    expect(query.apply(rows).map((r) => r.id), ['a', 'b', 'c']);
    query.ascending = false;
    expect(query.apply(rows).map((r) => r.id), ['c', 'b', 'a']);
    final closed = PaymentReviewRecord({...record('closed', payment: 'pending',
      fulfilment: 'reconciliation_required').data, 'resolutionReason': 'hold_closed_unpaid'});
    expect(transactionStatus(closed), 'Expired');
    expect(TransactionTotals([closed]).pendingAmount, 0);
    final bookingExpired = PaymentReviewRecord({...record('expired-booking', payment: 'pending',
      fulfilment: 'awaiting_payment').data, 'bookingStatus': 'expired'});
    expect(transactionStatus(bookingExpired), 'Expired');
    expect(TransactionTotals([bookingExpired]).pendingAmount, 0);
  });
  testWidgets('refresh resets a disappeared branch predicate visibly', (tester) async {
    tester.view.physicalSize = const Size(1600, 1300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = Repository()..rows = [record('north')];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: TransactionWorkspace(
      repository: repo, isCurrent: () => true, onOpen: (_) {}, onMode: (_) {}))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('Branch:All')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('North').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('Branch:North')), findsOneWidget);
    repo.rows = [record('south', branch: 'South')];
    await tester.tap(find.text('Refresh'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('Branch:All')), findsOneWidget);
    expect(find.text('1–1 of 1'), findsOneWidget);
  });
  test(
      'Malaysia presets and custom inclusive calendar end use UTC+8 boundaries',
      () {
    final now = DateTime.utc(2026, 11, 26, 16); // 27 November midnight MYT
    final today = TransactionDateRange.preset(TransactionDatePreset.today, now);
    expect(today.start, DateTime.utc(2026, 11, 26, 16));
    expect(today.contains(now.millisecondsSinceEpoch - 1), false);
    expect(today.contains(now.millisecondsSinceEpoch), true);
    expect(
        today.contains(DateTime.utc(2026, 11, 27, 16).millisecondsSinceEpoch),
        false);
    expect(
        TransactionDateRange.preset(TransactionDatePreset.last7Days, now).start,
        DateTime.utc(2026, 11, 20, 16));
    expect(
        TransactionDateRange.preset(TransactionDatePreset.last30Days, now)
            .start,
        DateTime.utc(2026, 10, 28, 16));
    expect(
        TransactionDateRange.preset(TransactionDatePreset.thisMonth, now).start,
        DateTime.utc(2026, 10, 31, 16));
    final leap = TransactionDateRange.calendar(
        DateTime(2024, 2, 29), DateTime(2024, 2, 29));
    expect(leap.end, DateTime.utc(2024, 2, 29, 16));
    expect(
        () => TransactionDateRange.calendar(
            DateTime(2026, 2, 2), DateTime(2026, 2, 1)),
        throwsArgumentError);
  });
  test(
      'paid-date query never substitutes creation time for missing payment date',
      () {
    final query = TransactionQuery()..dateBasis = TransactionDateBasis.paid;
    final rows = [
      record('missing'),
      record('paid', paid: DateTime.utc(2026).millisecondsSinceEpoch)
    ];
    expect(query.apply(rows).map((r) => r.id), ['paid']);
  });
  test(
      'branch, type, provider and reference search all restrict the same result set',
      () {
    final rows = [
      record('north'),
      record('south', branch: 'South'),
      record('plan', branch: '', kind: 'MembershipPurchase')
    ];
    final query = TransactionQuery()..branch = 'South';
    expect(query.apply(rows).map((r) => r.id), ['south']);
    query.branch = 'All';
    query.search = 'bill-north';
    expect(query.apply(rows).map((r) => r.id), ['north']);
    query.search = '';
    query.type = 'Membership';
    expect(query.apply(rows).map((r) => r.id), ['plan']);
    expect(transactionBranch(rows.last), 'Organization-wide membership');
    query.provider = 'Billplz';
    expect(query.apply(rows), isEmpty);
  });
  test(
      'verified, active pending and completed refunds are disjoint and precise',
      () {
    final rows = [
      record('verified', amount: 1234),
      record('pending', payment: 'pending', amount: 2345),
      record('expired', payment: 'pending', fulfilment: 'expired'),
      record('failed', payment: 'pending', fulfilment: 'failed'),
      record('refund', refund: 'completed', amount: 3456),
      record('approved',
          refund: 'approved',
          fulfilment: 'reconciliation_required',
          amount: 4567)
    ];
    final totals = TransactionTotals(rows);
    expect(totals.verifiedAmount, 5801);
    expect(totals.pendingAmount, 2345);
    expect(totals.refundedAmount, 3456);
    expect(totals.attentionCount, 1);
    for (final status in [
      'Paid & Verified',
      'Pending',
      'Expired',
      'Failed',
      'Refunded'
    ]) {
      final query = TransactionQuery()..status = status;
      expect(
          query.apply(rows).every((r) => transactionStatus(r) == status), true);
    }
  });
  test('reads all server cursor pages before cross-page totals/search/export',
      () async {
    final repo = Repository()
      ..rows = List.generate(45, (i) => record('row-$i', amount: 100 + i));
    final rows = await loadAllTransactions(repo, isCurrent: () => true);
    expect(repo.cursors, [null, '20', '40']);
    expect(rows.length, 45);
    expect(TransactionTotals(rows).verifiedAmount, 5490);
    final query = TransactionQuery()..search = 'bill-row-44';
    final filtered = query.apply(rows);
    expect(filtered.single.id, 'row-44');
    expect(transactionCsv(filtered)[1][5], '1.44');
  });
  test(
      'revoked authorization, repeated cursor, duplicate and incomplete scan fail closed',
      () async {
    final repo = Repository()..rows = [record('a')];
    expect(() => loadAllTransactions(repo, isCurrent: () => false),
        throwsA(isA<PaymentReviewException>()));
    expect(repo.cursors, isEmpty);
    var checks = 0;
    await expectLater(loadAllTransactions(repo, isCurrent: () => ++checks < 2),
        throwsA(isA<PaymentReviewException>()));
    repo.repeat = true;
    await expectLater(loadAllTransactions(repo, isCurrent: () => true),
        throwsA(isA<PaymentReviewException>()));
    await expectLater(
        loadAllTransactions(repo, isCurrent: () => true, maxPages: 1),
        throwsA(isA<PaymentReviewException>()));
    repo.repeat = false;
    repo.rows = [record('a'), record('a')];
    await expectLater(loadAllTransactions(repo, isCurrent: () => true),
        throwsA(isA<PaymentReviewException>()));
  });
  test(
      'CSV allowlist, money, dates, statuses and formula escaping match source',
      () {
    final r = PaymentReviewRecord({
      ...record('a', member: '=SUM(A1)', refund: 'completed', amount: 1999)
          .data,
      'secret': 'never-export',
      'checkoutUrl': 'https://secret',
      'paidToken': 'hidden'
    });
    final csv = transactionCsv([r]);
    expect(csv[1][2], "'=SUM(A1)");
    expect(csv[1][5], '19.99');
    expect(csv[1][6], 'Refunded');
    expect(csv[1][14], '');
    expect(csv.toString(), isNot(contains('never-export')));
    expect(csv.toString(), isNot(contains('https://secret')));
  });
  testWidgets(
      'table pages, cross-page search, KPI filter and export use complete records',
      (tester) async {
    tester.view.physicalSize = const Size(1700, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = Repository()
      ..rows = List.generate(
          25,
          (i) => record('row-$i',
              amount: 100, payment: i == 24 ? 'pending' : 'cleared'));
    List<List<Object?>>? exported;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: TransactionWorkspace(
                repository: repo,
                isCurrent: () => true,
                onOpen: (_) {},
                onMode: (_) {},
                exportRows: (rows) => exported = rows))));
    await tester.pumpAndSettle();
    expect(find.text('1–20 of 25'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Next page'));
    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    expect(find.text('21–25 of 25'), findsOneWidget);
    await tester.ensureVisible(find.text('Pending Payment Amount'));
    await tester.tap(find.text('Pending Payment Amount'));
    await tester.pumpAndSettle();
    expect(find.text('1–1 of 1'), findsOneWidget);
    await tester.ensureVisible(find.text('Export CSV'));
    await tester.tap(find.text('Export CSV'));
    await tester.pumpAndSettle();
    expect(exported!.length, 2);
    expect(exported![1][0], 'row-24');
    await tester.tap(find.text('Clear Filters'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'bill-row-24');
    await tester.pumpAndSettle();
    expect(find.text('1–1 of 1'), findsOneWidget);
    expect(repo.actions, 0);
  });
  testWidgets('load failure hides totals and disables export', (tester) async {
    final repo = Repository()..fail = true;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: TransactionWorkspace(
                repository: repo,
                isCurrent: () => true,
                onOpen: (_) {},
                onMode: (_) {}))));
    await tester.pumpAndSettle();
    expect(find.textContaining('Totals and export are unavailable'),
        findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Export CSV'))
            .onPressed,
        isNull);
    expect(find.text('RM 0.00'), findsNothing);
  });
  testWidgets(
      'business drawer reads actual detail and does not fabricate payment date/events',
      (tester) async {
    tester.view.physicalSize = const Size(1800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = Repository()..rows = [record('detail')];
    await tester.pumpWidget(MaterialApp(
        home: PaymentsScreen(
            live: true,
            businessTransactions: true,
            repository: repo,
            isCurrent: () => true)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'bill-detail');
    await tester.pumpAndSettle();
    final readsBeforeDetail = repo.cursors.length;
    final view = find.text('View details');
    await tester.ensureVisible(view);
    await tester.tap(view);
    await tester.pumpAndSettle();
    expect(find.text('Transaction: detail'), findsOneWidget);
    expect(find.text('Paid / verified (MYT)'), findsOneWidget);
    expect(find.text('Not recorded'), findsWidgets);
    expect(find.text('No unresolved exception recorded'), findsOneWidget);
    await tester.tap(find.byTooltip('Close details'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'bill-detail');
    expect(repo.cursors.length, readsBeforeDetail);
    expect(repo.actions, 0);
  });
}
