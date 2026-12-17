import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import '../../../test_support/member_demo_render_fonts.dart'
    show flutterTestFontPath;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/chatbot.dart';
import 'package:gainpath_domain/gainpath_domain.dart' show SessionScope;
import 'package:gainpath_mobile/features/chatbot/application/fitness_assistant_context.dart';
import 'package:gainpath_mobile/features/analytics/domain/local_member_progress_repository.dart';
import 'package:gainpath_mobile/features/chatbot/presentation/member/assistant_reply_view.dart';
import 'package:gainpath_mobile/features/chatbot/presentation/member/assistant_reply_view_model.dart';

void main() {
  for (final query in ['会员详情', 'keahlian saya']) {
    test('localized context preserves canonical membership fields: $query',
        () async {
      final context = FitnessAssistantContext(
          scope: SessionScope(userId: 'member', organizationId: 'org'),
          isCurrent: () => true,
          loadProgress: () async => LocalMemberProgressSnapshot(records: []),
          loadMembership: () async =>
              {'organizationId': 'org', 'memberId': 'member'});
      final message = await context.reply(query);
      final attachment = message!.attachment as FitnessFactsAttachment;
      final plan = attachment.facts
          .singleWhere((f) => f.key == 'Current effective plan');
      expect(plan.label, isNot('Current effective plan'));
      final translated = FitnessFactsAttachment(
          title: attachment.title,
          kind: attachment.kind,
          subtitle: attachment.subtitle,
          facts: [FitnessFact(plan.label, 'Basic', key: plan.key)]);
      final view = AssistantReplyViewModel.fromMessage(
          ChatMessage('Records', false, attachment: translated));
      expect(view.currentTier, 'Basic');
      expect(view.statusLabel, 'Current plan');
    });
  }
  test('localized workout retains exercise identity, score and timestamp', () {
    final view = AssistantReplyViewModel.fromMessage(const ChatMessage(
        'Records', false,
        attachment: FitnessFactsAttachment(
            title: '训练记录',
            kind: FitnessFactsKind.workoutSummary,
            subtitle: 'Saved records',
            facts: [
              FitnessFact('动作', 'Squat', key: 'Exercise'),
              FitnessFact('估算动作评分', '80%', key: 'Estimated Form Score'),
              FitnessFact('完成时间', '2026-11-27', key: 'Completed')
            ])));
    expect(view, isA<WorkoutSummaryReply>());
    expect(view.conclusion, contains('Squat'));
    expect(view.stats.single.value, '80%');
    expect(view.caption, '2026-11-27');
  });
  test(
      'historical membership cannot label saved metadata as current verification',
      () {
    final view = AssistantReplyViewModel.fromMessage(const ChatMessage(
        'Saved', false,
        attachment: FitnessFactsAttachment(
            title: 'Your membership',
            kind: FitnessFactsKind.membership,
            subtitle: 'Historical cache',
            facts: [
              FitnessFact('Current effective plan', 'Premium'),
              FitnessFact('Your verified benefits', 'Saved gym benefit')
            ])));
    expect(view.stats.first.label, 'Recorded plan');
    expect(view.statusLabel, 'Historical snapshot');
    expect(view.benefitsLabel, 'Saved benefits');
    expect(view.actions, isEmpty);
  });
  test('explicit kind wins over legacy titles and action labels', () {
    final result = AssistantReplyViewModel.fromMessage(const ChatMessage(
        'Recorded health data', false,
        attachment: FitnessFactsAttachment(
            kind: FitnessFactsKind.healthMetrics,
            title: 'Your membership',
            subtitle: 'Health records',
            facts: [
              FitnessFact('Weight', '72 kg')
            ],
            actions: [
              FitnessFactAction('Membership', FitnessFactTarget.membership)
            ])));
    expect(result, isA<RecommendationReply>());
    expect(result.stats.single.value, '72 kg');
  });
  test(
      'legacy single attachment and multiple sections share one ordered accessor',
      () {
    const first =
        FitnessFactsAttachment(title: 'First', subtitle: '', facts: []);
    const second =
        FitnessFactsAttachment(title: 'Second', subtitle: '', facts: []);
    const message = ChatMessage('Both', false,
        attachment: first, attachments: [first, second]);
    expect(message.attachment, same(first));
    expect(message.attachments, [first, second]);
    expect(() => message.attachments.clear(), throwsUnsupportedError);
    expect(const ChatMessage('New', false, attachments: [second]).attachment,
        same(second));
  });
  test('trend sanitizes nonfinite values and orders only its explicit group',
      () {
    final trend = ComparableMetricTrendAttachment(
        title: 'Weight',
        metric: 'Weight',
        unit: 'kg',
        comparisonGroup: 'body-weight',
        source: 'Health records',
        timeZone: 'Asia/Kuala_Lumpur',
        points: [
          MetricTrendPoint(recordedAt: DateTime.utc(2026, 11, 2), value: 72),
          MetricTrendPoint(recordedAt: DateTime.utc(2026, 11, 1), value: 73),
          MetricTrendPoint(
              recordedAt: DateTime.utc(2026, 11, 3), value: double.nan)
        ]);
    expect(trend.points.map((p) => p.value), [73, 72]);
    expect(trend.comparisonGroup, 'body-weight');
  });
  testWidgets(
      'multiple metric sections and empty trends remain visible at large text',
      (tester) async {
    tester.view.physicalSize = const Size(320, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final message = ChatMessage('Your records', false, attachments: [
      const FitnessFactsAttachment(
          kind: FitnessFactsKind.healthMetrics,
          title: 'Health summary',
          subtitle: 'Health records checked today',
          facts: [FitnessFact('Weight', '72 kg')]),
      const FitnessFactsAttachment(
          kind: FitnessFactsKind.mealSummary,
          title: 'Meal summary',
          subtitle: 'Meal records checked today',
          facts: [FitnessFact('Recorded meals', '3')]),
      ComparableMetricTrendAttachment(
          title: 'Comparable weight',
          metric: 'Weight',
          unit: 'kg',
          comparisonGroup: 'body-weight',
          points: [],
          source: 'Health records',
          timeZone: 'Asia/Kuala_Lumpur'),
    ]);
    await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Scaffold(
                body: SingleChildScrollView(
                    child: Padding(
                        padding: const EdgeInsets.all(12),
                        child:
                            AssistantMessageReplyView(message: message)))))));
    await tester.pumpAndSettle();
    expect(find.text('Health summary'), findsOneWidget);
    expect(find.text('72 kg'), findsOneWidget);
    expect(find.text('Meal summary'), findsOneWidget);
    expect(find.text('No comparable measurements available.'), findsOneWidget);
    expect(find.text('Source: Health records'), findsOneWidget);
    expect(find.textContaining('chart times shown in UTC'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final large in [false, true]) {
    testWidgets('comparable chart renders ${large ? "large" : "normal"}',
        (tester) async {
      tester.view.physicalSize = Size(large ? 320 : 390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await (FontLoader('Roboto')
              ..addFont(File(flutterTestFontPath('Roboto-Regular.ttf'))
                  .readAsBytes()
                  .then(ByteData.sublistView)))
            .load();
      });
      final boundary = GlobalKey();
      final trend = ComparableMetricTrendAttachment(
          title: 'Recorded body weight',
          metric: 'Body weight',
          unit: 'kg',
          comparisonGroup: 'Same recorded measurement',
          source: 'Your health records',
          timeZone: 'Asia/Kuala_Lumpur',
          points: [
            MetricTrendPoint(recordedAt: DateTime.utc(2026, 11, 1), value: 73),
            MetricTrendPoint(
                recordedAt: DateTime.utc(2026, 11, 5), value: 72.5),
            MetricTrendPoint(recordedAt: DateTime.utc(2026, 11, 9), value: 72),
          ]);
      await tester.pumpWidget(MaterialApp(
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(large ? 2 : 1)),
              child: child!),
          home: RepaintBoundary(
              key: boundary,
              child: Scaffold(
                  body: SingleChildScrollView(
                      padding: const EdgeInsets.all(12),
                      child: ComparableMetricTrendCard(trend: trend))))));
      await tester.pumpAndSettle();
      expect(find.textContaining('72.5 kg'), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (const bool.fromEnvironment('GAINPATH_RENDER_CHATBOT_REPLIES')) {
        await tester.runAsync(() async {
          final image = await (boundary.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: 1);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final directory =
              Directory('../../build/chatbot-reply-presentation/screenshots')
                ..createSync(recursive: true);
          await File(
                  '${directory.path}/comparable-trend-${large ? "320-large" : "390"}.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
    });
  }
}
