import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/chatbot.dart';
import 'package:gainpath_domain/gainpath_domain.dart' show SessionScope;
import 'package:gainpath_mobile/infrastructure/firebase/firebase_chat_repository.dart';

void main() {
  test('saved factual cards survive reload as readonly historical snapshots',
      () async {
    final scope = SessionScope(userId: 'member', organizationId: 'org');
    final stored = <String>[];
    Future<Map<String, dynamic>> transport(Map<String, dynamic> q) async {
      if (q['action'] == 'bookmark') stored.add(q['text'] as String);
      if (q['action'] == 'removeBookmark') stored.remove(q['text']);
      return {
        'bookmarks': List<String>.of(stored),
        'disclaimer': {'text': 'Notice', 'revision': 1},
        'acknowledged': true
      };
    }

    FirebaseChatRepository repository() => FirebaseChatRepository(
        scope: scope,
        activeScope: () => scope,
        currentUid: () => 'member',
        transport: transport,
        contextualReplyWithHistory: (q, history) async =>
            const ChatMessage('Saved training', false, attachments: [
              FitnessFactsAttachment(
                  title: 'Your last workout',
                  kind: FitnessFactsKind.workoutSummary,
                  subtitle: 'Device records',
                  facts: [
                    FitnessFact('动作', 'Squat', key: 'Exercise')
                  ],
                  actions: [
                    FitnessFactAction('Report', FitnessFactTarget.workoutReport)
                  ])
            ]));
    final first = repository();
    final reply = await first.generateReply(text: 'my workout', history: []);
    await first.setBookmarked(reply.text, true);
    final restored = repository();
    await restored.initialize();
    expect(restored.savedAdvice, ['Saved training']);
    await restored.generateReply(text: 'my workout again', history: []);
    final card = restored.savedMessage(restored.savedAdvice.single).attachment
        as FitnessFactsAttachment;
    expect(card.facts.single.value, 'Squat');
    expect(card.facts.single.key, 'Exercise');
    expect(card.actions, isEmpty);
    expect(card.subtitle, contains('Historical cache'));
    await restored.setBookmarked('Saved training', false);
    expect(stored, isEmpty);
  });
  test('history reaches scoped local resolver without provider requests',
      () async {
    final scope = SessionScope(userId: 'm', organizationId: 'o');
    final repository = FirebaseChatRepository(
        scope: scope,
        activeScope: () => scope,
        currentUid: () => 'm',
        transport: (_) async => throw StateError('Provider must not be called'),
        contextualReplyWithHistory: (q, h) async =>
            ChatMessage(h.first.text, false));
    final result = await repository.generateReply(
        text: 'compare that', history: [const ChatMessage('Squat', true)]);
    expect(result.text, 'Squat');
  });
  test(
      'public followup uses branch from any card without forwarding private history',
      () async {
    final scope = SessionScope(userId: 'm', organizationId: 'o');
    Map<String, dynamic>? sent;
    final repository = FirebaseChatRepository(
        scope: scope,
        activeScope: () => scope,
        currentUid: () => 'm',
        transport: (q) async {
          sent = q;
          return {'text': 'Which day?', 'responseId': 'r'};
        });
    await repository.generateReply(text: 'at that gym next week', history: [
      ChatMessage('Public choices', false, attachments: [
        const FitnessFactsAttachment(
            title: 'Choices', subtitle: 'Public', facts: []),
        BranchChatAttachment(
            'o', {'branchId': 'branch', 'displayName': 'Central'})
      ]),
      const ChatMessage('private earlier context', true)
    ]);
    expect(sent!['branchContext'], 'Central');
    expect(sent!.containsKey('history'), isFalse);
  });
}
