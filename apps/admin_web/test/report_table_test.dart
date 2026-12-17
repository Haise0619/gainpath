import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_admin_web/features/analytics/presentation/admin/report_table.dart';

void main() {
  testWidgets('report pages preserve all rows and page ten at a time',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ReportTable(
                    table: DataTable(
                        columns: const [DataColumn(label: Text('Date'))],
                        rows: List.generate(
                            12,
                            (i) => DataRow(
                                cells: [DataCell(Text('Record $i'))]))))))));
    expect(find.text('1–10 of 12 records'), findsOneWidget);
    expect(find.text('Record 10'), findsNothing);
    await tester.tap(find.byTooltip('Next records'));
    await tester.pumpAndSettle();
    expect(find.text('11–12 of 12 records'), findsOneWidget);
    expect(find.text('Record 10'), findsOneWidget);
    await tester.tap(find.byTooltip('Previous records'));
    await tester.pumpAndSettle();
    expect(find.text('Record 0'), findsOneWidget);
  });
  testWidgets('detail records require explicit expansion', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body:
                ReportDetails(count: 2, child: Text('Private detail rows')))));
    expect(find.text('Private detail rows'), findsNothing);
    await tester.tap(find.text('View detailed records (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Private detail rows'), findsOneWidget);
  });
}
