import 'firebase_function_transport.dart';
import 'package:gainpath_domain/workout.dart' show exerciseImageUri;
import 'firebase_data_scope.dart';
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:gainpath_domain/gainpath_domain.dart';

import '../../features/workout/data/published_routine.dart';
import '../../features/workout/domain/published_routine_catalog_repository.dart';

class FirebasePublishedRoutineRepository
    implements PublishedRoutineCatalogRepository {
  FirebasePublishedRoutineRepository({
    required this.scope,
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    this.activeScope,
    this.loadRoutineCovers,
    this.pageSize = 20,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance {
    for (final id in [scope.userId, scope.organizationId]) {
      if (id.contains('/') || id == '.' || id == '..') {
        throw ArgumentError('Routine scope requires document IDs.');
      }
    }
    if (pageSize < 1 || pageSize > 50) {
      throw ArgumentError('Routine pages must contain 1–50 items.');
    }
  }

  @override
  final SessionScope scope;
  final SessionScope? Function()? activeScope;
  final Future<Map<String, String>> Function(List<String>)? loadRoutineCovers;
  final int pageSize;
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  void _checkSession() {
    if (_auth.currentUser?.uid != scope.userId ||
        (activeScope != null && activeScope!() != scope)) {
      throw StateError('Your session changed. Sign in again.');
    }
  }

  Query<Map<String, dynamic>> _published() => _firestore
      .scopeRoot(scope)
      .collection('content')
      .where('status', isEqualTo: 'published')
      .where('kind', whereIn: const ['routine', 'routine_v2']);

  Future<List<PublishedRoutine>> _withCovers(
      List<PublishedRoutine> items) async {
    final missing = items
        .where((item) => item.coverImageUrl?.isNotEmpty != true)
        .map((item) => item.id)
        .toList();
    if (missing.isEmpty) return items;
    Map<String, String> covers = {};
    try {
      if (loadRoutineCovers != null) {
        covers = await loadRoutineCovers!(missing);
      } else if (scope.datasetScope == null) {
        for (var offset = 0; offset < missing.length; offset += 25) {
          final batch =
              missing.sublist(offset, (offset + 25).clamp(0, missing.length));
          final response =
              await firebaseScopedCallable(scope, 'branchManagementCommand')
                  .call({
            'action': 'publishedRoutineCovers',
            'organizationId': scope.organizationId,
            'routineIds': batch,
          });
          final data = Map<String, dynamic>.from(response.data as Map);
          covers.addAll({
            for (final id in batch)
              if (data[id] is String) id: data[id] as String
          });
        }
      }
    } catch (_) {
      // Covers are optional; published workout discovery remains available.
    }
    _checkSession();
    return [
      for (final item in items)
        if (item.coverImageUrl?.isNotEmpty != true &&
            exerciseImageUri(covers[item.id]) != null)
          item.withCoverImageUrl(covers[item.id]!)
        else
          item
    ];
  }

  @override
  Future<PublishedRoutinePage> loadPage({String? afterId}) async {
    _checkSession();
    Query<Map<String, dynamic>> query =
        _published().orderBy(FieldPath.documentId);
    if (afterId != null) {
      _checkId(afterId);
      query = query.startAfter([afterId]);
    }
    final results = await query
        .limit(pageSize + 1)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 20));
    _checkSession();
    final scanned = results.docs.take(pageSize).toList();
    final items = <String, PublishedRoutine>{};
    final successors = <String, PublishedRoutine?>{};
    for (final doc in scanned) {
      final original = PublishedRoutine.fromDocument(doc.id, doc.data());
      PublishedRoutine item = original;
      if (original.schemaVersion == 1) {
        final blueprint = original.sourceBlueprintId;
        if (!successors.containsKey(blueprint)) {
          final successor = await loadById('routine_v2_$blueprint');
          if (successor != null &&
              (successor.schemaVersion != 2 ||
                  successor.sourceBlueprintId != blueprint)) {
            throw const FormatException('Invalid routine successor identity');
          }
          successors[blueprint] = successor;
        }
        item = successors[blueprint] ?? original;
      }
      items[item.id] = item;
    }
    _checkSession();
    return PublishedRoutinePage(
        List.unmodifiable(await _withCovers(items.values.toList())),
        nextCursor: results.docs.length > pageSize ? scanned.last.id : null);
  }

  @override
  Future<PublishedRoutine?> loadById(String id) async {
    _checkSession();
    _checkId(id);
    // Equality on document ID can cause Rules to evaluate the actual draft
    // resource and deny the query. A bounded published range preserves the
    // normal list authorization and reads at most one authorized document.
    final result = await _published()
        .orderBy(FieldPath.documentId)
        .startAt([id])
        .limit(1)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 20));
    _checkSession();
    if (result.docs.isEmpty || result.docs.single.id != id) return null;
    return (await _withCovers([
      PublishedRoutine.fromDocument(
          result.docs.single.id, result.docs.single.data())
    ]))
        .single;
  }

  void _checkId(String id) {
    if (id.trim().isEmpty || id.contains('/') || id == '.' || id == '..') {
      throw ArgumentError('A published content document ID is required.');
    }
  }

  /// Compatibility for consumers that still request one deterministic record.
  Future<PublishedRoutine?> load() async {
    final page = await loadPage();
    return page.items.isEmpty ? null : page.items.first;
  }
}
