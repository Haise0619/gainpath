import 'package:gainpath_mobile/features/recommendation/presentation/member/recommendation_content_card.dart';
import 'package:gainpath_mobile/features/recommendation/presentation/member/recommendation_presentation_copy.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/gainpath_domain.dart' show SessionScope;
import 'package:gainpath_mobile/features/recommendation/application/member_recommendation_repository.dart';
import 'package:gainpath_mobile/features/recommendation/presentation/member/member_recommendations_view.dart';
import 'package:gainpath_mobile/infrastructure/firebase/firebase_member_recommendations.dart';
import 'package:gainpath_mobile/infrastructure/firebase/firebase_app_check_readiness.dart';
import 'package:gainpath_ui/gainpath_ui.dart';
import 'package:google_fonts/google_fonts.dart';
import 'member_recommendation_repository_test.dart' show memberDetail;

final scope = SessionScope(userId: 'm1', organizationId: 'gym1');
FirebaseAppCheckReadiness readiness() => FirebaseAppCheckReadiness(
    mode: 'production',
    supported: true,
    activate: (_) async {},
    token: () async => 'synthetic-test-token');
Map<String, Object?> page(Map<String, Object?> detail) => {
      'schemaVersion': 1,
      'mode': 'accepted_workout',
      'organizationId': 'gym1',
      'enabled': true,
      'recommendations': [detail],
      'nextAfterId': null,
    };
void main() {
  test('legacy ranking reasons use exercise context and preserve useful goals',
      () {
    const source =
        'Reviewed educational mapping supports the selected learning objective.';
    expect(recommendationPresentationReason(source, 'Squat'),
        'Guidance for your Squat practice.');
    expect(source,
        'Reviewed educational mapping supports the selected learning objective.');
    expect(
        recommendationPresentationReason(
            'Build confidence with your strength goal.', 'Squat'),
        'Build confidence with your strength goal.');
    expect(
        recommendationPresentationReason(
            'Deterministic eligible candidate order', null),
        'Guidance for your exercise practice.');
  });
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  testWidgets(
      'notification signals coalesce and retain cards during refresh without polling',
      (t) async {
    final updates = StreamController<void>.broadcast();
    final repo = RpcMemberRecommendationRepository(
        scope: scope,
        isCurrent: () => true,
        invoke: (_) async => memberDetail());
    var calls = 0, invalidations = 0;
    Completer<MemberRecommendationPage>? pending;
    final record =
        MemberRecommendationDetail.parse(memberDetail(), 'gym1', 'r1');
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: MemberRecommendationsView(
                    repository: repo,
                    isCurrent: () => true,
                    updates: updates.stream,
                    onInvalidate: () => invalidations++,
                    onOpenTarget: (_, __) async {},
                    loadPage: ({required bool history, String? afterId}) async {
                      calls++;
                      return pending?.future ??
                          Future.value(
                              MemberRecommendationPage(records: [record]));
                    })))));
    await t.pumpAndSettle();
    expect(calls, 1);
    pending = Completer<MemberRecommendationPage>();
    updates.add(null);
    updates.add(null);
    updates.add(null);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(calls, 2);
    expect(invalidations, 3);
    expect(find.text('Coach Alex'), findsOneWidget);
    pending.complete(MemberRecommendationPage(records: [record]));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 65));
    expect(calls, 2);
    await t.pumpWidget(const SizedBox());
    await updates.close();
  });
  testWidgets('returning Home retains usable cards during a pending refresh',
      (t) async {
    var visible = true;
    Completer<MemberRecommendationPage>? pending;
    final repo = RpcMemberRecommendationRepository(
        scope: scope,
        isCurrent: () => true,
        invoke: (_) async => memberDetail());
    final record =
        MemberRecommendationDetail.parse(memberDetail(), 'gym1', 'r1');
    var calls = 0;
    Widget screen() => MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: MemberRecommendationsView(
                    repository: repo,
                    visible: visible,
                    isCurrent: () => true,
                    onOpenTarget: (_, __) async {},
                    loadPage: ({required bool history, String? afterId}) async {
                      calls++;
                      return pending?.future ??
                          MemberRecommendationPage(records: [record]);
                    }))));
    await t.pumpWidget(screen());
    await t.pumpAndSettle();
    expect(calls, 1);
    expect(
        t
            .widget<RecommendationContentCard>(
                find.byType(RecommendationContentCard))
            .busy,
        false);
    visible = false;
    await t.pumpWidget(screen());
    pending = Completer<MemberRecommendationPage>();
    visible = true;
    await t.pumpWidget(screen());
    await t.pump();
    expect(calls, 2);
    expect(find.text('Coach Alex'), findsOneWidget);
    expect(
        t
            .widget<RecommendationContentCard>(
                find.byType(RecommendationContentCard))
            .busy,
        false);
    pending.complete(MemberRecommendationPage(records: [record]));
    await t.pumpAndSettle();
    expect(find.text('Coach Alex'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('returning Home discovers a delayed automatic delivery',
      (t) async {
    var visible = false, calls = 0;
    final repo = RpcMemberRecommendationRepository(
        scope: scope,
        isCurrent: () => true,
        invoke: (_) async => memberDetail());
    Widget screen() => MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(
          child: MemberRecommendationsView(
              repository: repo,
              visible: visible,
              isCurrent: () => true,
              onOpenTarget: (_, __) async {},
              loadPage: ({required bool history, String? afterId}) async {
                calls++;
                return MemberRecommendationPage(
                    records: calls < 3
                        ? []
                        : [
                            MemberRecommendationDetail.parse(
                                memberDetail(), 'gym1', 'r1'),
                          ]);
              }),
        )));
    await t.pumpWidget(screen());
    await t.pumpAndSettle();
    visible = true;
    await t.pumpWidget(screen());
    await t.pumpAndSettle();
    expect(find.text('Coach Alex'), findsNothing);
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    expect(find.text('Coach Alex'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });
  test('disabled client never calls Firebase or seeds recommendations',
      () async {
    var calls = 0;
    final r = FirebaseMemberRecommendations(
        scope: scope,
        enabled: false,
        isCurrent: () => true,
        currentUid: () => 'm1',
        readiness: readiness(),
        invoke: (_) async {
          calls++;
          return {};
        });
    expect((await r.loadPage(history: false)).enabled, false);
    expect(r.recommendation.enabled, false);
    expect(calls, 0);
  });
  test('canonical page rejects prepared and fictional data and binds scope',
      () async {
    var raw = {...memberDetail(), 'mode': 'accepted_workout'};
    final requests = <Map<String, Object?>>[];
    final r = FirebaseMemberRecommendations(
        scope: scope,
        enabled: true,
        isCurrent: () => true,
        currentUid: () => 'm1',
        readiness: readiness(),
        invoke: (q) async {
          requests.add(q);
          return page(raw);
        });
    final result = await r.loadPage(history: false);
    expect(result.records.single.targetLabel, 'Coach Alex');
    expect(r.recommendation.fixtureOnly, false);
    expect(requests.single['operation'], 'member.recommendation.list');
    expect((requests.single['data'] as Map)['organizationId'], 'gym1');
    raw = {...raw, 'deliveredAtMillis': null};
    await expectLater(r.loadPage(history: false), throwsFormatException);
    raw = {...memberDetail()};
    await expectLater(r.loadPage(history: false), throwsFormatException);
  });
  test('account drift while canonical request waits rejects delayed result',
      () async {
    var current = true;
    final pending = Completer<Object?>();
    final started = Completer<void>();
    final r = FirebaseMemberRecommendations(
        scope: scope,
        enabled: true,
        isCurrent: () => current,
        currentUid: () => 'm1',
        readiness: readiness(),
        invoke: (_) {
          started.complete();
          return pending.future;
        });
    final load = r.loadPage(history: false);
    await started.future;
    current = false;
    pending.complete(page({...memberDetail(), 'mode': 'accepted_workout'}));
    await expectLater(load, throwsA(isA<MemberRecommendationUnavailable>()));
  });
  for (final width in [320.0, 360.0, 390.0]) {
    testWidgets('delivered feed at $width and 200 percent', (t) async {
      t.view.physicalSize = Size(width, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      var openings = 0;
      final actions = <String>[];
      final repo = RpcMemberRecommendationRepository(
          scope: scope,
          isCurrent: () => true,
          invoke: (q) async {
            actions.add(q['action']! as String);
            return memberDetail();
          });
      final requests = <bool>[];
      await t.pumpWidget(MaterialApp(
          theme: AppTheme.build(),
          builder: (c, child) => MediaQuery(
              data: MediaQuery.of(c)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: child!),
          home: Scaffold(
              body: SingleChildScrollView(
                  child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: MemberRecommendationsView(
                          repository: repo,
                          isCurrent: () => true,
                          loadPage: (
                              {required bool history, String? afterId}) async {
                            requests.add(history);
                            return MemberRecommendationPage(records: [
                              MemberRecommendationDetail.parse(
                                  memberDetail(), 'gym1', 'r1')
                            ]);
                          },
                          onOpenTarget: (_, __) async {
                            openings++;
                          }))))));
      await t.pumpAndSettle();
      expect(find.text('Coach Alex'), findsOneWidget);
      expect(actions, isEmpty);
      expect(find.text('History'), findsNothing);
      expect(requests, [false]);
      await t.scrollUntilVisible(find.text('View Coach'), 160,
          scrollable: find.byType(Scrollable).first);
      await t.tap(find.text('View Coach'));
      await t.pumpAndSettle();
      expect(openings, 1);
      expect(actions, ['resolve', 'read']);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  }
}
