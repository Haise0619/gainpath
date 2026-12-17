import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import 'package:gainpath_admin_web/features/analytics/application/admin_reporting_gateway.dart';
import 'package:gainpath_admin_web/features/analytics/presentation/admin/original_report_data_widgets.dart';
import 'admin_original_reporting_layout_test.dart' as fixture;

void main(){
  testWidgets('recorded receipt chart inspection retains full dates and MYR units', (tester) async {
    final gateway=fixture.OriginalLayoutGateway()..dense=true;
    final snapshot=await gateway.load(AdminReportQuery(range:DateTimeRange(start:DateTime(2026,11,1),end:DateTime(2026,11,3))));
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:OriginalReceiptTrend(snapshot:snapshot))));
    final chart=tester.widget<TrendChart>(find.byType(TrendChart));
    final first=snapshot.operations!.daily.first;
    expect(chart.data!.first.categoryLabel,first.date);
    await tester.tapAt(tester.getTopLeft(find.byType(TrendChart))+const Offset(2,20));
    await tester.pump();
    expect(find.text('${first.date} · Recorded collections: ${reportMoney(first.receiptsMinor)}'),findsOneWidget);
  });
}
