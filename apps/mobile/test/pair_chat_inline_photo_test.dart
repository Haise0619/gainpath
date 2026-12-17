import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_mobile/features/coaching/presentation/shared/pair_chat_attachment.dart';
import 'pair_chat_media_upload_test.dart' show MediaRepo;

const photo = PairChatAttachment(
    id: 'photo',
    kind: 'image',
    storagePath: 'private/photo',
    mimeType: 'image/jpeg',
    byteLength: 100,
    width: 100,
    height: 200);

class PhotoRepo extends MediaRepo {
  int downloads = 0, cleanups = 0, cancels = 0;
  Completer<PairChatLocalMedia> pending = Completer();
  @override
  PairChatMediaTransfer<PairChatLocalMedia> downloadMedia(
      PairChatAttachment a, void Function(double) progress) {
    downloads++;
    return PairChatMediaTransfer(
        done: pending.future,
        cancel: () async {
          cancels++;
        });
  }

  void complete() => pending.complete(PairChatLocalMedia(
      path: '/private/photo.jpg',
      dispose: () async {
        cleanups++;
      }));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('leases deduplicate downloads and retain until cache disposal',
      () async {
    final repo = PhotoRepo();
    final cache = PairChatMediaCache(repository: repo, isCurrent: () => true);
    final first = cache.acquire(photo), second = cache.acquire(photo);
    expect(repo.downloads, 1);
    repo.complete();
    final a = await first, b = await second;
    await a.dispose();
    await a.dispose();
    await b.dispose();
    final c = await cache.acquire(photo);
    expect(repo.downloads, 1);
    expect(repo.cleanups, 0);
    await cache.dispose();
    await c.dispose();
    await cache.dispose();
    expect(repo.cleanups, 1);
  });
  test('late result is removed after disposal', () async {
    final repo = PhotoRepo();
    final cache = PairChatMediaCache(repository: repo, isCurrent: () => true);
    final failed = expectLater(cache.acquire(photo), throwsStateError);
    await cache.dispose();
    repo.complete();
    await failed;
    expect(repo.cleanups, 1);
    await expectLater(cache.acquire(photo), throwsStateError);
    expect(repo.downloads, 1);
  });
  test('failed transfers retry and account changes reject pending results',
      () async {
    final repo = PhotoRepo();
    var current = true;
    final cache =
        PairChatMediaCache(repository: repo, isCurrent: () => current);
    final failed = expectLater(cache.acquire(photo), throwsStateError);
    repo.pending.completeError(StateError('offline'));
    await failed;
    repo.pending = Completer();
    final rejected = expectLater(cache.acquire(photo), throwsStateError);
    current = false;
    repo.complete();
    await rejected;
    expect(repo.downloads, 2);
    expect(repo.cleanups, 1);
    await cache.dispose();
  });
  for (final own in [false, true]) {
    testWidgets('inline photo loads automatically and retries for own=$own',
        (tester) async {
      final repo = PhotoRepo();
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: PairChatAttachmentBubble(
                  attachment: photo,
                  repository: repo,
                  isCurrent: () => true,
                  own: own))));
      expect(repo.downloads, 1);
      expect(find.text('View photo'), findsNothing);
      expect(find.textContaining('Photo ·'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      repo.pending.completeError(StateError('offline'));
      await tester.pumpAndSettle();
      expect(find.text('Retry photo'), findsOneWidget);
      repo.pending = Completer();
      await tester.tap(find.text('Retry photo'));
      await tester.pump();
      expect(repo.downloads, 2);
      await tester.pumpWidget(const SizedBox());
      repo.complete();
      await tester.pumpAndSettle();
      expect(repo.cleanups, 1);
    });
  }
}
