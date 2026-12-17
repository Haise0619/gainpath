import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_admin_web/features/membership/payment_review_repository.dart';
import 'package:gainpath_admin_web/features/membership/presentation/admin/refunds_screen.dart';
import 'package:gainpath_admin_web/features/membership/presentation/admin/transaction_workspace.dart';
import 'package:gainpath_ui/gainpath_ui.dart';

import '../../../test_support/fyp_render_support.dart';

class RenderMockRepo implements PaymentReviewRepository {
  static final int now = DateTime.now().millisecondsSinceEpoch;

  final List<PaymentReviewRecord> records = [
    PaymentReviewRecord({
      'bookingId': 'tx-202611-0101',
      'memberId': 'user-m-4421',
      'memberDisplayName': 'Marcus Vance',
      'branchName': 'Downtown Flagship',
      'kind': 'MembershipPurchase',
      'amountMinor': 19900,
      'currency': 'MYR',
      'paymentStatus': 'cleared',
      'fulfilmentStatus': 'confirmed',
      'provider': 'xendit',
      'billId': 'inv-xnd-0101',
      'createdAtMillis': now - const Duration(days: 2).inMilliseconds,
      'paymentConfirmedAtMillis':
          now - const Duration(days: 2).inMilliseconds + 600000,
    }),
    PaymentReviewRecord({
      'bookingId': 'tx-202611-0102',
      'memberId': 'user-m-3918',
      'memberDisplayName': 'Sophia Chen',
      'branchName': 'West Bay',
      'kind': '',
      'amountMinor': 12000,
      'currency': 'MYR',
      'paymentStatus': 'cleared',
      'fulfilmentStatus': 'confirmed',
      'bookingStatus': 'completed',
      'provider': 'billplz',
      'billId': 'inv-bp-0102',
      'createdAtMillis': now - const Duration(days: 5).inMilliseconds,
      'paymentConfirmedAtMillis':
          now - const Duration(days: 5).inMilliseconds + 500000,
    }),
    PaymentReviewRecord({
      'bookingId': 'tx-202611-0103',
      'memberId': 'user-m-5120',
      'memberDisplayName': 'Lucas Wright',
      'branchName': 'North Point',
      'kind': '',
      'amountMinor': 8000,
      'currency': 'MYR',
      'paymentStatus': 'pending',
      'fulfilmentStatus': 'awaiting_payment',
      'bookingStatus': 'confirmed',
      'provider': 'xendit',
      'billId': 'inv-xnd-0103',
      'createdAtMillis': now - const Duration(days: 8).inMilliseconds,
    }),
    PaymentReviewRecord({
      'bookingId': 'tx-202611-0104',
      'memberId': 'user-m-6211',
      'memberDisplayName': 'Amira Zahra',
      'branchName': 'Downtown Flagship',
      'kind': 'MembershipPurchase',
      'amountMinor': 29900,
      'currency': 'MYR',
      'paymentStatus': 'cleared',
      'fulfilmentStatus': 'reconciliation_required',
      'refundStatus': 'completed',
      'resolutionReason': 'duplicate_charge_refunded',
      'provider': 'xendit',
      'billId': 'inv-xnd-0104',
      'createdAtMillis': now - const Duration(days: 12).inMilliseconds,
      'paymentConfirmedAtMillis':
          now - const Duration(days: 12).inMilliseconds + 300000,
    }),
    PaymentReviewRecord({
      'bookingId': 'tx-202611-0105',
      'memberId': 'user-m-7304',
      'memberDisplayName': 'Ethan Hunt',
      'branchName': 'West Bay',
      'kind': '',
      'amountMinor': 15000,
      'currency': 'MYR',
      'paymentStatus': 'pending',
      'fulfilmentStatus': 'reconciliation_required',
      'resolutionReason': 'bill_creation_uncertain',
      'provider': 'billplz',
      'billId': 'inv-bp-0105',
      'createdAtMillis': now - const Duration(days: 15).inMilliseconds,
    }),
  ];

  @override
  Future<PaymentReviewPage> load({String? afterId}) async {
    return PaymentReviewPage(records);
  }

  @override
  Future<PaymentReviewDetail> detail(String bookingId) async {
    final r = records.firstWhere((e) => e.id == bookingId,
        orElse: () => records.first);
    return PaymentReviewDetail(
      r,
      events: [
        {
          'source': r.text('provider'),
          'type': 'payment.cleared',
          'createdAtMillis': 1732500600000,
          'details': {'amountMinor': r.amountMinor},
        },
      ],
    );
  }

  @override
  Future<PaymentReviewDetail> manage(
    String bookingId,
    String action, {
    required String requestId,
    String? reason,
    String? billId,
    String? refundOrderId,
  }) async {
    return detail(bookingId);
  }
}

void main() {
  testWidgets(
      'Render and capture screenshot artifacts for Transactions Page Redesign',
      (tester) async {
    final resetFonts = await installFypOfflineFonts();
    addTearDown(resetFonts);

    final buildDir = Directory('../../build/admin-transactions-redesign')
      ..createSync(recursive: true);
    final brainDir = Directory(
        'C:/Users/Ngzhe/.gemini/antigravity/brain/2e9bce9b-03ec-4533-aa97-83c6a91f9314')
      ..createSync(recursive: true);

    Future<void> capture(GlobalKey key, String name) async {
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final byteData =
            await image.toByteData(format: ui.ImageByteFormat.png);
        final bytes = byteData!.buffer.asUint8List();

        await File('${buildDir.path}/$name').writeAsBytes(bytes);
        await File('${brainDir.path}/$name').writeAsBytes(bytes);
        image.dispose();
      });
    }

    final repo = RenderMockRepo();

    // 1. Transactions Desktop View at 1440x900
    {
      tester.view.resetPhysicalSize();
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;

      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(),
          home: Scaffold(
            body: PaymentsScreen(
              key: UniqueKey(),
              mode: PaymentsMode.transactions,
              businessTransactions: true,
              repository: repo,
              isCurrent: () => true,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await capture(key, 'admin_transactions_desktop_1440.png');
    }

    // 2. Transactions with Advanced Filter Drawer Open at 1440x900
    {
      tester.view.resetPhysicalSize();
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;

      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(),
          home: Scaffold(
            body: PaymentsScreen(
              key: UniqueKey(),
              mode: PaymentsMode.transactions,
              businessTransactions: true,
              repository: repo,
              isCurrent: () => true,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Tap Filters button to open drawer
      await tester.tap(find.text('Filters'));
      await tester.pumpAndSettle();

      await capture(key, 'admin_transactions_filter_drawer_1440.png');
    }

    // 3. Transactions Responsive Cards at 600x900 (Mobile)
    {
      tester.view.resetPhysicalSize();
      tester.view.physicalSize = const Size(600, 900);
      tester.view.devicePixelRatio = 1;

      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(),
          home: Scaffold(
            body: PaymentsScreen(
              key: UniqueKey(),
              mode: PaymentsMode.transactions,
              businessTransactions: true,
              repository: repo,
              isCurrent: () => true,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await capture(key, 'admin_transactions_mobile_cards_600.png');
    }

    // 4. Reconciliation Surface at 1440x900
    {
      tester.view.resetPhysicalSize();
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;

      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(),
          home: Scaffold(
            body: PaymentsScreen(
              key: UniqueKey(),
              mode: PaymentsMode.reconciliation,
              businessTransactions: true,
              repository: repo,
              isCurrent: () => true,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await capture(key, 'admin_reconciliation_desktop_1440.png');
    }
  });
}
