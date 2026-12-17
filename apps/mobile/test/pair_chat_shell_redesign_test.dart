import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_mobile/features/coaching/presentation/shared/pair_chat_screen.dart';
import 'pair_chat_test.dart' show PairChatFake;

void main() {
  for (final role in ['member', 'coach']) {
    testWidgets('$role chat shell preserves system text and session details',
        (t) async {
      final repo = PairChatFake();
      final p = repo.page();
      repo.latestOverride = PairChatPage(
          conversationId: p.conversationId,
          peerId: p.peerId,
          peerName: 'Jackson Tan',
          serverNowMillis: p.serverNowMillis,
          canSend: true,
          reason: p.reason,
          context: p.context,
          messages: [
            PairChatMessage(
                id: 'notice',
                senderRole: 'system',
                text:
                    '[Automated Notice]: Session ended. Follow-up is available.',
                sentAtMillis: p.serverNowMillis),
            PairChatMessage(
                id: 'one',
                senderRole: role,
                text: 'First message',
                sentAtMillis: p.serverNowMillis + 1000),
            PairChatMessage(
                id: 'two',
                senderRole: role,
                text: 'Second message',
                sentAtMillis: p.serverNowMillis + 2000)
          ]);
      await t.pumpWidget(MaterialApp(
          home: PairChatScreen(
              repository: repo, isCurrent: () => true, ownRole: role)));
      await t.pumpAndSettle();
      expect(find.text('JT'), findsOneWidget);
      expect(find.text(role == 'member' ? 'Coach' : 'Member'), findsOneWidget);
      expect(
          find.text(
              '[Automated Notice]: Session ended. Follow-up is available.'),
          findsOneWidget);
      expect(find.byKey(const ValueKey('system-notice')), findsOneWidget);
      expect(
          t.getTopLeft(find.text('Second message')).dy -
              t.getBottomLeft(find.text('First message')).dy,
          lessThan(65));
      expect(t.getSize(find.byType(PairSessionCard)).height, lessThan(85));
      await t.tap(find.byType(PairSessionCard));
      await t.pumpAndSettle();
      expect(find.text('Session details'), findsOneWidget);
      expect(find.text('Timezone: Asia/Kuala_Lumpur'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    });
    testWidgets('$role read-only chat keeps reason and no composer', (t) async {
      final repo = PairChatFake()..writable = false;
      await t.pumpWidget(MaterialApp(
          home: PairChatScreen(
              repository: repo, isCurrent: () => true, ownRole: role)));
      await t.pumpAndSettle();
      expect(find.text(repo.page().reason), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
