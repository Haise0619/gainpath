import 'dart:async';
import 'dart:io';
import 'package:flutter/painting.dart';
import 'package:gainpath_domain/coaching.dart';

/// Private temporary files scoped to one conversation and signed-in session.
/// Callers release leases; the conversation owner disposes the cache.
class PairChatMediaCache {
  PairChatMediaCache({required this.repository, required this.isCurrent});
  final PairChatMediaRepository repository;
  final bool Function() isCurrent;
  final Map<String, _MediaEntry> _entries = {};
  bool _disposed = false;
  bool get _current => !_disposed && isCurrent();

  Future<PairChatLocalMedia> acquire(PairChatAttachment attachment,
      {void Function(double)? onProgress}) async {
    if (!_current) {
      unawaited(dispose());
      throw StateError('Conversation access expired');
    }
    final key = attachment.storagePath;
    var entry = _entries[key];
    if (entry == null) {
      entry = _MediaEntry();
      _entries[key] = entry;
      final captured = entry;
      try {
        captured.transfer = repository.downloadMedia(attachment, (value) {
          if (!_current) {
            unawaited(dispose());
            return;
          }
          captured.progress = value;
          for (final listener
              in List<void Function(double)>.of(captured.listeners)) {
            listener(value);
          }
        });
        captured.done = captured.transfer!.done.then((local) async {
          if (!_current) {
            await _removeFile(local);
            throw StateError('Conversation access expired');
          }
          captured.local = local;
          return local;
        }).catchError((Object error, StackTrace stack) {
          if (identical(_entries[key], captured)) _entries.remove(key);
          Error.throwWithStackTrace(error, stack);
        });
      } catch (_) {
        _entries.remove(key);
        rethrow;
      }
    }
    if (onProgress != null) {
      entry.listeners.add(onProgress);
      onProgress(entry.progress);
    }
    try {
      final local = await entry.done;
      if (!_current) throw StateError('Conversation access expired');
      entry.leases++;
      var released = false;
      return PairChatLocalMedia(
          path: local.path,
          dispose: () async {
            if (released) return;
            released = true;
            entry!.leases--;
          });
    } finally {
      if (onProgress != null) entry.listeners.remove(onProgress);
    }
  }

  /// Drop an unreadable completed file before an explicit retry.
  Future<void> evict(PairChatAttachment attachment) async {
    final entry = _entries[attachment.storagePath];
    if (entry == null || entry.local == null) return;
    _entries.remove(attachment.storagePath);
    final local = entry.local!;
    entry.local = null;
    await _removeFile(local);
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final entries = _entries.values.toList();
    _entries.clear();
    await Future.wait(entries.map((entry) async {
      entry.listeners.clear();
      try {
        await entry.transfer?.cancel();
      } catch (_) {}
      final local = entry.local;
      entry.local = null;
      if (local != null) await _removeFile(local);
    }));
  }

  static Future<void> _removeFile(PairChatLocalMedia local) async {
    try {
      await FileImage(File(local.path)).evict();
    } finally {
      await local.dispose();
    }
  }
}

class _MediaEntry {
  PairChatMediaTransfer<PairChatLocalMedia>? transfer;
  late Future<PairChatLocalMedia> done;
  PairChatLocalMedia? local;
  double progress = 0;
  int leases = 0;
  final Set<void Function(double)> listeners = {};
}
