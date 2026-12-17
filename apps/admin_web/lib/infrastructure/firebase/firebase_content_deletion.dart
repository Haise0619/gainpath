import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:gainpath_domain/gainpath_domain.dart' show SessionScope;
import 'package:gainpath_domain/workout.dart' show ContentDeletionBlocked;

import 'firebase_function_transport.dart';

Future<void> deleteCatalogEntry({
  required SessionScope scope,
  required String action,
  required String itemId,
  required Map<String, dynamic> baseline,
  required void Function() checkSession,
  FirebaseFunctions? functions,
}) async {
  checkSession();
  final updatedAt = baseline['updatedAt'];
  final revision = baseline['editRevision'] ?? 0;
  if (revision is! int || revision < 0) {
    throw const FormatException(
        'Reload the catalog and check this item before deleting.');
  }
  final updatedAtMillis = updatedAt is Timestamp
      ? updatedAt.millisecondsSinceEpoch
      : baseline['updatedAtMillis'] is int
          ? baseline['updatedAtMillis'] as int
          : null;
  try {
    final result = await firebaseScopedCallable(
      scope,
      'exerciseCatalogCommand',
      functions: functions,
    ).call({
      'schemaVersion': 1,
      'organizationId': scope.organizationId,
      'action': action,
      'itemId': itemId,
      'requestId':
          '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(0x7fffffff)}',
      'expectedRevision': revision,
      'expectedUpdatedAtMillis': updatedAtMillis,
    });
    checkSession();
    final response = result.data;
    if (response is! Map ||
        response['schemaVersion'] != 1 ||
        response['deleted'] != true ||
        response['itemId'] != itemId) {
      throw const FormatException(
          'Deletion could not be confirmed. Reload before retrying.');
    }
  } on FirebaseFunctionsException catch (error) {
    checkSession();
    final message = error.message?.trim() ?? '';
    switch (error.code) {
      case 'failed-precondition':
        throw ContentDeletionBlocked(message.isEmpty
            ? 'This item is still referenced by another record.'
            : message);
      case 'aborted':
      case 'not-found':
        throw FormatException(message.isEmpty
            ? 'The item changed or was already removed. Reload before retrying.'
            : message);
      case 'permission-denied':
      case 'unauthenticated':
        throw const FormatException(
            'Use an authorized Admin account to delete this item.');
      case 'unavailable':
        if (message.isNotEmpty && message.toLowerCase() != error.code) {
          throw FormatException(message);
        }
        throw const FormatException(
            'Deletion could not be confirmed. Reload before retrying.');
      default:
        throw const FormatException(
            'Deletion could not be confirmed. Reload before retrying.');
    }
  }
}
