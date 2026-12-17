import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/coaching.dart';
import 'package:gainpath_mobile/features/coaching/application/pair_chat_media_upload.dart';

class MediaRepo implements PairChatMediaRepository {
  int reservations = 0, uploads = 0, finalizations = 0, cancellations = 0;
  bool failFinal = true;
  Completer<void>? uploadWait;
  Completer<PairChatMediaReservation>? reservationWait;
  final page = const PairChatPage(
      conversationId: 'conversation',
      peerId: 'peer',
      peerName: 'Coach',
      serverNowMillis: 1,
      canSend: true,
      reason: '',
      messages: []);
  @override
  Future<PairChatMediaReservation> reserveMedia(
      {required String conversationId,
      required String peerId,
      required String requestId,
      required PairChatMediaSelection file}) async {
    reservations++;
    if (reservationWait != null) return reservationWait!.future;
    return const PairChatMediaReservation(
        id: 'reservation', storagePath: 'private/path', expiresAtMillis: 999);
  }

  @override
  PairChatMediaTransfer<void> uploadMedia(PairChatMediaReservation reservation,
      PairChatMediaSelection file, void Function(double) progress) {
    uploads++;
    progress(.5);
    return PairChatMediaTransfer(
        done: uploadWait?.future ?? Future.value(),
        cancel: () async {
          if (uploadWait != null && !uploadWait!.isCompleted)
            uploadWait!.completeError(StateError('cancelled'));
        });
  }

  @override
  Future<PairChatPage> finalizeMedia(
      {required String conversationId,
      required String peerId,
      required String reservationId,
      required String caption}) async {
    finalizations++;
    if (failFinal) throw StateError('lost acknowledgement');
    return page;
  }

  @override
  Future<void> cancelMedia(
      {required String conversationId,
      required String peerId,
      required String reservationId}) async {
    cancellations++;
  }

  @override
  PairChatMediaTransfer<PairChatLocalMedia> downloadMedia(
          PairChatAttachment attachment, void Function(double) progress) =>
      throw UnimplementedError();
}

void main() {
  const file = PairChatMediaSelection(
      path: '/selected.jpg',
      name: 'photo.jpg',
      mimeType: 'image/jpeg',
      byteLength: 10);
  test(
      'retry preserves one reservation and does not upload again after unconfirmed finalize',
      () async {
    final repo = MediaRepo();
    final upload = PairChatMediaUpload(
        repository: repo, isCurrent: () => true, newRequestId: () => 'same');
    await expectLater(
        upload.send(
            conversationId: 'conversation',
            peerId: 'peer',
            file: file,
            caption: 'Form'),
        throwsStateError);
    repo.failFinal = false;
    await upload.send(
        conversationId: 'conversation',
        peerId: 'peer',
        file: file,
        caption: 'Form');
    expect(repo.reservations, 1);
    expect(repo.uploads, 1);
    expect(repo.finalizations, 2);
    upload.dispose();
  });
  test('late reservation after cancellation is never reused for a new draft',
      () async {
    final repo = MediaRepo()
      ..reservationWait = Completer<PairChatMediaReservation>();
    final upload = PairChatMediaUpload(repository: repo, isCurrent: () => true);
    final sending = upload.send(
        conversationId: 'conversation',
        peerId: 'peer',
        file: file,
        caption: '');
    final rejected = expectLater(sending, throwsStateError);
    await Future<void>.delayed(Duration.zero);
    await upload.cancel();
    repo.reservationWait!.complete(const PairChatMediaReservation(
        id: 'old', storagePath: 'old', expiresAtMillis: 999));
    await rejected;
    expect(repo.uploads, 0);
    repo.reservationWait = null;
    repo.failFinal = false;
    await upload.send(
        conversationId: 'conversation',
        peerId: 'peer',
        file: file,
        caption: '');
    expect(repo.reservations, 2);
    expect(repo.uploads, 1);
    upload.dispose();
  });
  test('account changes during upload prevent finalization', () async {
    var current = true;
    final repo = MediaRepo()..uploadWait = Completer<void>();
    final upload =
        PairChatMediaUpload(repository: repo, isCurrent: () => current);
    final sending = upload.send(
        conversationId: 'conversation',
        peerId: 'peer',
        file: file,
        caption: '');
    final expectation = expectLater(sending, throwsStateError);
    await Future<void>.delayed(Duration.zero);
    current = false;
    repo.uploadWait!.complete();
    await expectation;
    expect(repo.finalizations, 0);
    upload.dispose();
  });
  test('cancel stops a staged upload without publishing a message', () async {
    final repo = MediaRepo()..uploadWait = Completer<void>();
    final upload = PairChatMediaUpload(repository: repo, isCurrent: () => true);
    final sending = upload.send(
        conversationId: 'conversation',
        peerId: 'peer',
        file: file,
        caption: '');
    final expectation = expectLater(sending, throwsStateError);
    await Future<void>.delayed(Duration.zero);
    await upload.cancel();
    await expectation;
    expect(repo.cancellations, 1);
    expect(repo.finalizations, 0);
    upload.dispose();
  });
}
