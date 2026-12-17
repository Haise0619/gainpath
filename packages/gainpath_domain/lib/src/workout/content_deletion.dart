/// The item is still required by another record and may be archived instead.
class ContentDeletionBlocked implements Exception {
  const ContentDeletionBlocked(this.message);

  final String message;

  @override
  String toString() => message;
}
