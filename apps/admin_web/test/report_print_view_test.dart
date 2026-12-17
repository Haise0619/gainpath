import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/analytics.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import 'package:gainpath_admin_web/features/analytics/presentation/admin/report_print_view.dart';

void main() {
  testWidgets('section PDF freezes the selected export projection',
      (tester) async {
    List<List<Object?>>? captured;
    var selected = 'Coach A';
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ReportPdfExportScope(
      onExport: (context, title, rows) => captured = rows,
      child: ReportSection(
          anchorKey: GlobalKey(),
          title: 'Coach performance',
          subtitle: 'Selected coach',
          live: true,
          exportFilename: 'coach.csv',
          exportRows: () => [
                ['Selected filter', selected]
              ],
          child: const SizedBox()),
    ))));
    await tester.tap(find.byTooltip('Export section PDF'));
    selected = 'Coach B';
    expect(captured!.last.last, 'Coach A');
  });
  testWidgets('account authority loss closes the print preview',
      (tester) async {
    var current = true;
    final report = ReportPrintDocument(
        title: 'Test report',
        subject: 'Synthetic',
        generatedAt: '2026-12-05 12:00',
        timeZone: 'Asia/Kuala_Lumpur',
        scope: [],
        metrics: [],
        sections: []);
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () => showReportPrintView(context, report,
                        isCurrent: () => current),
                    child: const Text('Preview'))))));
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    expect(find.text('PDF preview · frozen report snapshot'), findsOneWidget);
    current = false;
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('PDF preview · frozen report snapshot'), findsNothing);
  });
}
