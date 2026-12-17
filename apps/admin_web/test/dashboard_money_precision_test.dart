import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_admin_web/app/di/app_repositories.dart';
import 'package:gainpath_admin_web/features/analytics/application/admin_reporting_gateway.dart';
import 'package:gainpath_admin_web/features/analytics/presentation/admin/admin_dashboard_screens.dart';
import 'package:gainpath_domain/gainpath_domain.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import 'package:google_fonts/google_fonts.dart';

class DecimalGateway implements AdminReportingGateway {
  @override
  Future<AdminReportingSnapshot> load(AdminReportQuery query) async =>
      AdminReportingSnapshot(
          query: query,
          capturedAt: DateTime.utc(2026, 12, 6),
          isAvailable: true,
          revenueTrend: [
            ReportingPoint(
                date: DateTime.utc(2026, 12, 1),
                label: '2026-12-01',
                value: 123.45),
            ReportingPoint(
                date: DateTime.utc(2026, 12, 2),
                label: '2026-12-02',
                value: 200.67)
          ]);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  testWidgets('dashboard revenue inspection preserves cents and full dates',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const session = AuthSession(
        userId: 'test-admin',
        organizationId: 'org-123',
        branchIds: ['branch-1'],
        displayName: 'Test Admin',
        email: 'admin@test.org',
        role: AppRole.admin);
    await tester.pumpWidget(AppRepositories.injected(
        session: session,
        reportingGatewayFactory: (_, __) => DecimalGateway(),
        child: const MaterialApp(
            home: AdminDashboardScreen(live: true, liveSession: session))));
    await tester.pumpAndSettle();
    final chart = find.byType(TrendChart);
    expect(chart, findsOneWidget);
    await tester.ensureVisible(chart);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getTopLeft(chart) + const Offset(2, 20));
    await tester.pump();
    expect(find.text('2026-12-01 · Revenue: MYR 123.45'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
