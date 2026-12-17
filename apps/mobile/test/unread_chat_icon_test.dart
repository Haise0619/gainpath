import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_mobile/features/coaching/presentation/shared/unread_chat_icon.dart';
import 'pair_chat_test.dart' show PairChatFake;

class InboxFake extends PairChatFake {
  int count = 3;
  bool fail = false;
  final cursors = <String?>[];
  @override
  Future<PairChatInboxPage> loadInbox({String? cursor}) async {
    cursors.add(cursor);
    if (fail) throw Exception('offline');
    return cursor == null
        ? PairChatInboxPage(
            [PairChatSummary(peerId: 'a', name: 'A', unreadCount: count)],
            nextCursor: 'next')
        : const PairChatInboxPage(
            [PairChatSummary(peerId: 'b', name: 'B', unreadCount: 2)]);
  }
}

void main() {
  testWidgets(
      'badge sums paginated unread counts and clears after a read refresh',
      (tester) async {
    final repo = InboxFake();
    await tester.pumpWidget(MaterialApp(
        home: UnreadChatIcon(repository: repo, isCurrent: () => true)));
    await tester.pumpAndSettle();
    expect(find.text('5'), findsOneWidget);
    expect(repo.cursors, [null, 'next']);
    repo.count = 0;
    ChatUnreadUpdates.refresh();
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('peer badge clears only that conversation and never marks read',
      (tester) async {
    final repo = InboxFake();
    await tester.pumpWidget(MaterialApp(
        home: UnreadChatIcon(
            repository: repo, peerId: 'a', isCurrent: () => true)));
    await tester.pumpAndSettle();
    expect(find.text('3'), findsOneWidget);
    repo.count = 0;
    ChatUnreadUpdates.refresh();
    await tester.pumpAndSettle();
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
    expect(repo.loads, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
      'refresh failure preserves badge and account invalidation hides it',
      (tester) async {
    final repo = InboxFake();
    var current = true;
    Widget app() => MaterialApp(
        home: UnreadChatIcon(repository: repo, isCurrent: () => current));
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    repo.fail = true;
    ChatUnreadUpdates.refresh();
    await tester.pumpAndSettle();
    expect(find.text('5'), findsOneWidget);
    current = false;
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
