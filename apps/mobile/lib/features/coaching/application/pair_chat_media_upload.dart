import 'dart:async';
import 'dart:math';
import 'package:gainpath_domain/coaching.dart';

/// One selected file/request remains stable across uncertain upload/finalize replies.
class PairChatMediaUpload {
  PairChatMediaUpload(
      {required this.repository,
      required this.isCurrent,
      String Function()? newRequestId})
      : newRequestId = newRequestId ??
            (() =>
                'media_${DateTime.now().microsecondsSinceEpoch}_${Random.secure().nextInt(1 << 32)}');
  final PairChatMediaRepository repository;
  final bool Function() isCurrent;
  final String Function() newRequestId;
  PairChatMediaReservation? _reservation;
  PairChatMediaTransfer<void>? _transfer;
  String? _request, _conversation, _peer, _caption, _path;
  bool _uploaded = false, _disposed = false, _busy = false;
  int _epoch = 0;
  String phase = 'idle';
  String? completedAttachmentId;
  bool get hasPending => _request != null;
  void _check(int epoch) {
    if (_disposed || !isCurrent() || epoch != _epoch) {
      throw StateError('Attachment operation cancelled or account changed');
    }
  }

  Future<PairChatPage> send(
      {required String conversationId,
      required String peerId,
      required PairChatMediaSelection file,
      required String caption,
      void Function(double, String)? onProgress}) async {
    file.validate();
    if (_busy) throw StateError('An attachment is already sending');
    final epoch = _epoch;
    _check(epoch);
    if (hasPending &&
        (_conversation != conversationId ||
            _peer != peerId ||
            _caption != caption ||
            _path != file.path)) {
      throw StateError(
          'Retry the same attachment and caption, or remove it first');
    }
    _request ??= newRequestId();
    _conversation = conversationId;
    _peer = peerId;
    _caption = caption;
    _path = file.path;
    _busy = true;
    try {
      phase = 'preparing';
      onProgress?.call(0, phase);
      if (_reservation == null) {
        final reserved = await repository.reserveMedia(
            conversationId: conversationId,
            peerId: peerId,
            requestId: _request!,
            file: file);
        _check(epoch);
        _reservation = reserved;
      }
      _check(epoch);
      if (!_uploaded) {
        phase = 'uploading';
        _transfer = repository.uploadMedia(_reservation!, file, (value) {
          if (!_disposed && isCurrent() && epoch == _epoch) {
            onProgress?.call(value.clamp(0, 1), phase);
          }
        });
        await _transfer!.done;
        _check(epoch);
        _uploaded = true;
        _transfer = null;
      }
      phase = 'checking';
      onProgress?.call(1, phase);
      final result = await repository.finalizeMedia(
          conversationId: conversationId,
          peerId: peerId,
          reservationId: _reservation!.id,
          caption: caption);
      _check(epoch);
      completedAttachmentId = _reservation!.id;
      _clear();
      return result;
    } finally {
      _busy = false;
    }
  }

  void _clear() {
    _reservation = null;
    _request = null;
    _conversation = null;
    _peer = null;
    _caption = null;
    _path = null;
    _uploaded = false;
    phase = 'idle';
  }

  Future<void> cancel() async {
    ++_epoch;
    final transfer = _transfer;
    _transfer = null;
    await transfer?.cancel();
    if (!_disposed && isCurrent() && _reservation != null) {
      try {
        await repository.cancelMedia(
            conversationId: _conversation!,
            peerId: _peer!,
            reservationId: _reservation!.id);
      } catch (_) {
        /* Uncertain sends are recovered by the next thread read; TTL cleans unpublished bytes. */
      }
    }
    _clear();
  }

  void dispose() {
    _disposed = true;
    ++_epoch;
    unawaited(_transfer?.cancel().catchError((_) {}));
    _transfer = null;
    _clear();
  }
}
