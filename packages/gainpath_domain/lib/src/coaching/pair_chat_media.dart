class PairChatAttachment {
  const PairChatAttachment(
      {required this.id,
      required this.kind,
      required this.storagePath,
      required this.mimeType,
      required this.byteLength,
      required this.width,
      required this.height,
      this.durationMillis});
  final String id, kind, storagePath, mimeType;
  final int byteLength, width, height;
  final int? durationMillis;
  factory PairChatAttachment.fromJson(Map<String, dynamic> data,
      {required String organizationId, required String conversationId}) {
    final id = data['id'],
        kind = data['kind'],
        bytes = data['byteLength'],
        w = data['width'],
        h = data['height'],
        duration = data['durationMillis'];
    if (id is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(id) ||
        !['image', 'video'].contains(kind) ||
        data['storagePath'] !=
            'orgs/$organizationId/pairChatMediaPublished/$conversationId/$id' ||
        bytes is! int ||
        bytes <= 0 ||
        bytes > 50 * 1024 * 1024 ||
        w is! int ||
        h is! int ||
        w <= 0 ||
        h <= 0 ||
        w > 4096 ||
        h > 4096 ||
        kind == 'image' &&
            (data['mimeType'] != 'image/jpeg' || bytes > 10 * 1024 * 1024) ||
        kind == 'video' &&
            (data['mimeType'] != 'video/mp4' ||
                duration is! int ||
                duration <= 0 ||
                duration > 60000))
      throw const FormatException('Invalid private attachment');
    return PairChatAttachment(
        id: id,
        kind: kind as String,
        storagePath: data['storagePath'] as String,
        mimeType: data['mimeType'] as String,
        byteLength: bytes,
        width: w,
        height: h,
        durationMillis: duration as int?);
  }
}

class PairChatMediaSelection {
  const PairChatMediaSelection(
      {required this.path,
      required this.name,
      required this.mimeType,
      required this.byteLength});
  final String path, name, mimeType;
  final int byteLength;
  bool get isVideo => mimeType == 'video/mp4';
  void validate() {
    if (!['image/jpeg', 'image/png', 'image/webp', 'video/mp4']
            .contains(mimeType) ||
        byteLength <= 0 ||
        byteLength > (isVideo ? 50 : 10) * 1024 * 1024)
      throw const FormatException(
          'Choose a photo up to 10 MB or an MP4 up to 50 MB and 60 seconds.');
  }
}

class PairChatMediaReservation {
  const PairChatMediaReservation(
      {required this.id,
      required this.storagePath,
      required this.expiresAtMillis});
  final String id, storagePath;
  final int expiresAtMillis;
}

class PairChatLocalMedia {
  const PairChatLocalMedia({required this.path, required this.dispose});
  final String path;
  final Future<void> Function() dispose;
}

class PairChatMediaTransfer<T> {
  const PairChatMediaTransfer({required this.done, required this.cancel});
  final Future<T> done;
  final Future<void> Function() cancel;
}
