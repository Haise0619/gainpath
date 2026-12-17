import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:gainpath_domain/coaching.dart';

/// Authenticated SDK transfers only; no public download-token URL is requested.
class FirebasePairChatMediaTransfers {
  FirebasePairChatMediaTransfers(
      {required this.check, this.downloadChunk, FirebaseStorage? storage})
      : _storage = storage;
  final void Function() check;
  final Future<Map<String, dynamic>> Function(PairChatAttachment, int)?
      downloadChunk;
  final FirebaseStorage? _storage;
  FirebaseStorage get storage => _storage ?? FirebaseStorage.instance;
  PairChatMediaTransfer<void> upload(PairChatMediaReservation reservation,
      PairChatMediaSelection file, void Function(double) progress) {
    bool cancelled = false;
    UploadTask? task;
    StreamSubscription<TaskSnapshot>? subscription;
    Future<void> work() async {
      try {
        file.validate();
        check();
        if (cancelled) throw StateError('Upload cancelled');
        final local = File(file.path);
        if (await local.length() != file.byteLength) {
          throw const FormatException(
              'Selected file changed. Choose it again.');
        }
        check();
        if (cancelled) throw StateError('Upload cancelled');
        task = storage
            .ref(reservation.storagePath)
            .putFile(local, SettableMetadata(contentType: file.mimeType));
        subscription = task!.snapshotEvents.listen((s) {
          try {
            check();
            if (!cancelled && s.totalBytes > 0) {
              progress(s.bytesTransferred / s.totalBytes);
            }
          } catch (_) {
            unawaited(task?.cancel());
          }
        }, onError: (_) {});
        await task;
        check();
        if (cancelled) throw StateError('Upload cancelled');
      } finally {
        await subscription?.cancel();
      }
    }

    return PairChatMediaTransfer(
        done: work(),
        cancel: () async {
          cancelled = true;
          await task?.cancel();
        });
  }

  PairChatMediaTransfer<PairChatLocalMedia> download(
      PairChatAttachment attachment, void Function(double) progress) {
    bool cancelled = false;
    DownloadTask? task;
    Directory? folder;
    StreamSubscription<TaskSnapshot>? subscription;
    Future<void>? cleaning;
    Future<void> clean() {
      final d = folder;
      if (d == null) return Future.value();
      return cleaning ??= () async {
        try {
          if (await d.exists()) await d.delete(recursive: true);
        } on FileSystemException {
          if (await d.exists()) rethrow;
        }
      }();
    }

    Future<PairChatLocalMedia> work() async {
      try {
        check();
        if (cancelled) throw StateError('Download cancelled');
        folder =
            await Directory.systemTemp.createTemp('gainpath-private-chat-');
        final file = File(
            '${folder!.path}/attachment.${attachment.kind == 'video' ? 'mp4' : 'jpg'}');
        check();
        if (cancelled) throw StateError('Download cancelled');
        if (downloadChunk != null) {
          final sink = file.openWrite();
          try {
            for (var offset = 0;
                offset < attachment.byteLength;
                offset += 1048576) {
              check();
              if (cancelled) throw StateError('Download cancelled');
              final row = await downloadChunk!(attachment, offset);
              check();
              if (cancelled) throw StateError('Download cancelled');
              final bytes = base64Decode(row['bytes'] as String);
              final expected =
                  (attachment.byteLength - offset).clamp(0, 1048576);
              if (row['offset'] != offset ||
                  row['totalBytes'] != attachment.byteLength ||
                  bytes.length != expected)
                throw const FormatException('Incomplete attachment');
              sink.add(bytes);
              progress((offset + bytes.length) / attachment.byteLength);
            }
          } finally {
            await sink.close();
          }
          return PairChatLocalMedia(path: file.path, dispose: clean);
        }
        task = storage.ref(attachment.storagePath).writeToFile(file);
        subscription = task!.snapshotEvents.listen((s) {
          try {
            check();
            if (!cancelled && s.totalBytes > 0) {
              progress(s.bytesTransferred / s.totalBytes);
            }
          } catch (_) {
            unawaited(task?.cancel());
          }
        }, onError: (_) {});
        await task;
        check();
        if (cancelled) throw StateError('Download cancelled');
        if (await file.length() != attachment.byteLength) {
          throw const FormatException('Incomplete attachment');
        }
        return PairChatLocalMedia(path: file.path, dispose: clean);
      } catch (_) {
        await clean();
        rethrow;
      } finally {
        await subscription?.cancel();
      }
    }

    return PairChatMediaTransfer(
        done: work(),
        cancel: () async {
          cancelled = true;
          await task?.cancel();
          await clean();
        });
  }
}
