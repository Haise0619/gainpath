import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_mobile/features/coaching/presentation/shared/pair_chat_screen.dart';
import 'package:google_fonts/google_fonts.dart';
import 'pair_chat_test.dart' show PairChatFake;
import 'pair_chat_media_upload_test.dart' show MediaRepo;

class MediaChatFake extends PairChatFake implements PairChatMediaRepository {
  final media = MediaRepo()..failFinal = false;
  String? caption;
  bool failSend = false;
  int downloads = 0;
  @override
  PairChatPage page({bool older = false}) => PairChatPage(
          conversationId: 'pair',
          peerId: 'coach',
          peerName: 'Jackson',
          serverNowMillis: 1,
          canSend: writable,
          reason: 'Read-only',
          mediaSupported: true,
          messages: const [
            PairChatMessage(
                id: 'image',
                senderRole: 'coach',
                text: 'Check this exercise',
                sentAtMillis: 1,
                attachment: PairChatAttachment(
                    id: 'image',
                    kind: 'image',
                    storagePath: 'private',
                    mimeType: 'image/jpeg',
                    byteLength: 2048,
                    width: 8,
                    height: 6))
          ]);
  @override
  Future<PairChatMediaReservation> reserveMedia(
          {required String conversationId,
          required String peerId,
          required String requestId,
          required PairChatMediaSelection file}) =>
      media.reserveMedia(
          conversationId: conversationId,
          peerId: peerId,
          requestId: requestId,
          file: file);
  @override
  PairChatMediaTransfer<void> uploadMedia(PairChatMediaReservation r,
          PairChatMediaSelection f, void Function(double) progress) =>
      media.uploadMedia(r, f, progress);
  @override
  Future<PairChatPage> finalizeMedia(
      {required String conversationId,
      required String peerId,
      required String reservationId,
      required String caption}) async {
    if (failSend) throw StateError('network interrupted');
    this.caption = caption;
    return page();
  }

  @override
  Future<void> cancelMedia(
          {required String conversationId,
          required String peerId,
          required String reservationId}) =>
      media.cancelMedia(
          conversationId: conversationId,
          peerId: peerId,
          reservationId: reservationId);
  @override
  PairChatMediaTransfer<PairChatLocalMedia> downloadMedia(
      PairChatAttachment a, void Function(double) progress) {
    downloads++;
    return PairChatMediaTransfer(
        done: Future.error(StateError('offline')), cancel: () async {});
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  for (final role in ['member', 'coach']) {
    testWidgets(
        '$role: selecting an image does not send it; explicit send carries the optional caption',
        (tester) async {
      final repo = MediaChatFake();
      await tester.pumpWidget(MaterialApp(
          home: PairChatScreen(
              repository: repo,
              isCurrent: () => true,
              ownRole: role,
              peerId: 'coach',
              pickAttachment: (video) async => const PairChatMediaSelection(
                  path: '/fixture.jpg',
                  name: 'training.jpg',
                  mimeType: 'image/jpeg',
                  byteLength: 2000))));
      await tester.pumpAndSettle();
      expect(repo.downloads, 1);
      await tester.tap(find.byTooltip('Attach photo or video'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gallery'));
      await tester.pumpAndSettle();
      expect(find.text('Send to Jackson'), findsOneWidget);
      expect(repo.media.reservations, 0);
      await tester.enterText(find.byType(TextField).last, 'My form question');
      await tester.tap(find.byTooltip('Send attachment'));
      await tester.pumpAndSettle();
      expect(repo.caption, 'My form question');
      expect(repo.media.uploads, 1);
      expect(find.text('training.jpg'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
    testWidgets(
        '$role: read-only chat retains private viewing but hides attachment sending',
        (tester) async {
      final repo = MediaChatFake()..writable = false;
      await tester.pumpWidget(MaterialApp(
          home: PairChatScreen(
              repository: repo,
              isCurrent: () => true,
              ownRole: 'member',
              peerId: 'coach')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Attach photo or video'), findsNothing);
      expect(find.text('Retry photo'), findsOneWidget);
      expect(repo.downloads, 1);
      await tester.tap(find.text('Retry photo'));
      await tester.pumpAndSettle();
      expect(repo.downloads, 2);
      expect(find.text('Retry photo'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
    testWidgets(
        '$role: preview cancellation does not upload and failed sends retry without reupload',
        (tester) async {
      final repo = MediaChatFake()..failSend = true;
      await tester.pumpWidget(MaterialApp(
          home: PairChatScreen(
              repository: repo,
              isCurrent: () => true,
              ownRole: 'member',
              peerId: 'coach',
              pickAttachment: (_) async => const PairChatMediaSelection(
                  path: '/fixture.jpg',
                  name: 'photo.jpg',
                  mimeType: 'image/jpeg',
                  byteLength: 2000))));
      await tester.pumpAndSettle();
      Future<void> choose() async {
        await tester.tap(find.byTooltip('Attach photo or video'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Gallery'));
        await tester.pumpAndSettle();
      }

      await choose();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(repo.media.reservations, 0);
      await choose();
      await tester.tap(find.byTooltip('Send attachment'));
      await tester.pumpAndSettle();
      expect(
          find.text('Send not confirmed. Tap Retry safely.'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(repo.media.uploads, 1);
      repo.failSend = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(repo.media.uploads, 1);
      expect(find.text('Retry'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
