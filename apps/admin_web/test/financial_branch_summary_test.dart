import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:gainpath_admin_web/features/analytics/presentation/admin/financial_branch_summary.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  final range = DateTimeRange(
      start: DateTime.utc(2026, 11, 1), end: DateTime.utc(2026, 12, 1));
  testWidgets(
      'branch financial summary uses server report and preserves unknown revenue',
      (tester) async {
    Map<String, dynamic>? input;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: FinancialBranchSummary(
      range: range,
      request: (value) async {
        input = value;
        return {
          'assignedCoaches': 3,
          'completedSessions': 2,
          'coachingMinor': 12500,
          'actualCoachingMinor': null,
          'branches': [
            {
              'branchId': 'main',
              'branchName': 'Main Branch',
              'assignedCoaches': 1,
              'completedSessions': 2,
              'coachingMinor': 10000,
              'actualCoachingMinor': null
            }
          ],
        };
      },
    ))));
    await tester.pumpAndSettle();
    expect(input!['action'], 'branchReport');
    expect(input!['scope'], 'all');
    expect(find.text('RM 125.00'), findsOneWidget);
    expect(find.text('Revenue generated'), findsNothing);
    expect(find.text('—'), findsOneWidget);
    await tester.tap(find.text('All branches'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Main Branch').last);
    await tester.pumpAndSettle();
    expect(find.text('RM 100.00'), findsOneWidget);
  });
  testWidgets(
      'branch report failure does not invent zero totals and supports retry',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: FinancialBranchSummary(
                range: range,
                request: (_) async {
                  calls++;
                  throw StateError('unavailable');
                }))));
    await tester.pumpAndSettle();
    expect(find.text('0'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(calls, 2);
  });
}
