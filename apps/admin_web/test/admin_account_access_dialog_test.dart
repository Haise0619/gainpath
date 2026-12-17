import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_admin_web/features/identity/presentation/admin/admin_account_access_dialog.dart';

Map<String, dynamic> account({
  String status = 'active',
  int revision = 2,
  int openBookings = 3,
  int paymentsToReview = 1,
  bool managedSuspension = false,
  String? deletionStatus,
  bool canReviewDeletion = false,
}) =>
    {
      'schemaVersion': 1,
      'status': status,
      'revision': revision,
      'pendingAccess': null,
      'managedSuspension': managedSuspension,
      'deletionStatus': deletionStatus,
      'canReviewDeletion': canReviewDeletion,
      'openBookings': openBookings,
      'upcomingBookings': openBookings,
      'paymentsToReview': paymentsToReview,
      'historyLimitReached': false,
    };

void main() {
  testWidgets('suspension shows impact and submits a reason and revision',
      (tester) async {
    final calls = <Map<String, Object?>>[];
    var changed = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
      builder: (context) => TextButton(
        onPressed: () async {
          changed = await showAdminAccountAccess(context,
              targetId: 'target',
              targetRole: 'coach',
              name: 'Alex', request: (input) async {
            calls.add(input);
            return input['action'] == 'accountAccessOverview'
                ? account()
                : account(
                    status: 'suspended', revision: 3, managedSuspension: true);
          });
        },
        child: const Text('Open'),
      ),
    ))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Open bookings'), findsOneWidget);
    expect(find.text('Payments needing review'), findsOneWidget);
    await tester.tap(find.text('Suspend account'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Requested by operations');
    await tester.tap(find.text('Confirm suspension'));
    await tester.pumpAndSettle();
    expect(calls.last, containsPair('targetRole', 'coach'));
    expect(calls.last, containsPair('expectedRevision', 2));
    expect(calls.last, containsPair('enabled', false));
    expect(calls.last, containsPair('reason', 'Requested by operations'));
    expect(find.text('Restore account'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(changed, isTrue);
  });

  testWidgets('deletion review displays blockers and preserves backend errors',
      (tester) async {
    var approves = 0;
    await tester.pumpWidget(MaterialApp(
        home: AdminAccountAccessDialog(
      targetId: 'm',
      targetRole: 'member',
      name: 'Sam',
      request: (input) async {
        if (input['action'] == 'reviewAccountDeletion') {
          approves++;
          throw FirebaseFunctionsException(
              code: 'failed-precondition',
              message:
                  'A refund is still under review. Resolve it before approval.');
        }
        return account(
            status: 'suspended',
            managedSuspension: true,
            deletionStatus: 'requested',
            openBookings: 0,
            paymentsToReview: 0,
            canReviewDeletion: true);
      },
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Approve request'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Identity checked');
    await tester.tap(find.text('Confirm approval'));
    await tester.pumpAndSettle();
    expect(approves, 1);
    expect(
        find.text(
            'A refund is still under review. Resolve it before approval.'),
        findsOneWidget);
    expect(find.text('Deletion requested'), findsOneWidget);
  });
}
