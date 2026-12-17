import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/gainpath_domain.dart';
import 'package:gainpath_mobile/features/analytics/application/member_measurements_repository.dart';
import 'package:gainpath_mobile/features/analytics/presentation/member/body_metrics_screen.dart';
import 'package:google_fonts/google_fonts.dart';
import 'member_measurements_repository_test.dart' show Drafts;
import 'support/fitness_profile_fake.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  testWidgets(
      'All loads existing pages once and keeps every record without writing profile',
      (tester) async {
    final scope = SessionScope(userId: 'member', organizationId: 'gainpath');
    final profiles = FakeProfileGateway();
    final profile = profiles.repository(scope);
    await profile.save(sampleProfile());
    final writes = profiles.writes;
    final pages = <Map<String, dynamic>>[];
    final measurements = MemberMeasurementsRepository(
        organizationId: 'gainpath',
        isCurrent: () => true,
        drafts: Drafts(),
        call: (request) async {
          expect(request['action'], 'list');
          pages.add(request);
          final index = request['before'] == null
              ? 0
              : (request['before'] as Map)['page'] as int;
          final time = DateTime.utc(2026, 12, 8 - index).millisecondsSinceEpoch;
          return {
            'schemaVersion': 1,
            'measurements': [
              {
                'id': 'record-$index',
                'weightGrams': 60000 + index * 100,
                'measuredAtMillis': time,
                'recordedAtMillis': time
              }
            ],
            if (index < 2) 'nextBefore': {'page': index + 1}
          };
        });
    await tester.pumpWidget(MaterialApp(
        home: ProfileBodyMetricsScreen(
            repository: profile,
            current: () => true,
            measurements: Future.value(measurements))));
    await tester.pumpAndSettle();
    expect(pages, hasLength(1));
    await tester.scrollUntilVisible(find.text('All'), 250,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(pages, hasLength(3));
    expect(find.textContaining('Based on loaded records'), findsNothing);
    expect(profiles.writes, writes);
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('weight-record-record-2')), 250,
        scrollable: find.byType(Scrollable).first);
    expect(
        find.byKey(const ValueKey('weight-record-record-2')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
