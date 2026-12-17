// SDK query doubles record method calls; these annotations apply only to
// this test fixture, never to runtime classes or architecture checks.
// ignore_for_file: subtype_of_sealed_class, must_be_immutable
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/gainpath_domain.dart';
import 'package:gainpath_mobile/infrastructure/firebase/firebase_published_routine_repository.dart';

Map<String, dynamic> document(String title, {String status = 'published'}) => {
      'schemaVersion': 1,
      'kind': 'routine',
      'status': status,
      'sourceBlueprintId': 'blueprint',
      'title': title,
      'estimatedMinutes': 30,
      'exercises': [
        {
          'exerciseId': 'exercise',
          'name': 'Fixture',
          'sets': 3,
          'reps': 8,
          'dayNumber': 1
        }
      ]
    };

class _User implements User {
  @override
  String get uid => 'member';
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Auth implements FirebaseAuth {
  bool signedIn = true;
  @override
  User? get currentUser => signedIn ? _User() : null;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Doc implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _Doc(this.id, this.value);
  @override
  final String id;
  final Map<String, dynamic> value;
  @override
  Map<String, dynamic> data() => value;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Snapshot implements QuerySnapshot<Map<String, dynamic>> {
  _Snapshot(this.docs);
  @override
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Firestore implements FirebaseFirestore {
  final documents = <String, Map<String, dynamic>>{
    'orgs/org/content/a': document('A'),
    'orgs/org/content/b': document('B'),
    'orgs/org/content/c': document('C'),
    'orgs/org/content/draft': document('Draft', status: 'draft'),
    'orgs/other/content/z': document('Other org'),
  };
  final reads = <({
    String path,
    Map<Object, Object?> filters,
    int limit,
    String? after,
    String? from,
    bool ordered,
    Source? source
  })>[];
  Completer<void>? delay;
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _Query(this, path);
  @override
  DocumentReference<Map<String, dynamic>> doc(String path) =>
      _Reference(this, path);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Reference implements DocumentReference<Map<String, dynamic>> {
  _Reference(this.db, this.path);
  final _Firestore db;
  @override
  final String path;
  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) =>
      _Query(db, '$path/$collectionPath');
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Query implements CollectionReference<Map<String, dynamic>> {
  _Query(this.db, this.path);
  final _Firestore db;
  @override
  final String path;
  final filters = <Object, Object?>{};
  int pageLimit = 999;
  String? after;
  String? from;
  bool ordered = false;
  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      _Reference(db, '${this.path}/$path');
  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    db.reads.add((
      path: path,
      filters: Map.of(filters),
      limit: pageLimit,
      after: after,
      from: from,
      ordered: ordered,
      source: options?.source
    ));
    await db.delay?.future;
    final entries = db.documents.entries.where((e) {
      if (!e.key.startsWith('$path/') ||
          e.key.substring(path.length + 1).contains('/')) {
        return false;
      }
      final id = e.key.split('/').last;
      return (after == null || id.compareTo(after!) > 0) &&
          (from == null || id.compareTo(from!) >= 0) &&
          filters.entries.every((f) => f.key is String
              ? (f.value is List
                  ? (f.value as List).contains(e.value[f.key])
                  : e.value[f.key] == f.value)
              : id == f.value);
    }).toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return _Snapshot(entries
        .take(pageLimit)
        .map((e) => _Doc(e.key.split('/').last, e.value))
        .toList());
  }

  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName == #where) {
      filters[i.positionalArguments.first] =
          i.namedArguments[#whereIn] ?? i.namedArguments[#isEqualTo];
      return this;
    }
    if (i.memberName == #limit) {
      pageLimit = i.positionalArguments.first as int;
      return this;
    }
    if (i.memberName == #orderBy) {
      ordered = true;
      return this;
    }
    if (i.memberName == #startAfter) {
      after = (i.positionalArguments.first as List).single as String;
      return this;
    }
    if (i.memberName == #startAt) {
      from = (i.positionalArguments.first as List).single as String;
      return this;
    }
    return super.noSuchMethod(i);
  }
}

void main() {
  test('missing published covers are hydrated from their own scoped routine IDs', () async {
    final db=_Firestore(),scope=SessionScope(userId:'member',organizationId:'org');
    List<String>? ids;
    final repository=FirebasePublishedRoutineRepository(scope:scope,firestore:db,auth:_Auth(),
      loadRoutineCovers:(requested) async {ids=requested;return {for(final id in requested) id:'https://example.test/$id-cover.jpg'};});
    final page=await repository.loadPage();
    expect(ids,containsAll(['a','b','c']));
    expect(page.items.first.coverImageUrl,'https://example.test/a-cover.jpg');
    expect((await repository.loadById('b'))!.coverImageUrl,'https://example.test/b-cover.jpg');
  });

  test(
      'actual adapter scopes the query before fetching and preserves publication filters',
      () async {
    final db = _Firestore();
    const root = 'orgs/gainpath/cohorts/fyp-v1';
    db.documents['$root/content/fictional'] = document('Fictional tutorial');
    db.documents['orgs/gainpath/content/private'] =
        document('Canonical tutorial');
    final scope = SessionScope(
        userId: 'member',
        organizationId: 'gainpath',
        datasetScope: const VerifiedDatasetScope(
            datasetId: 'fyp-v1',
            seedId: 'gainpath-fyp-v1',
            revision: 1,
            rootPath: root));
    final repository = FirebasePublishedRoutineRepository(
        scope: scope, firestore: db, auth: _Auth(), activeScope: () => scope);
    expect((await repository.loadPage()).items.map((r) => r.id), ['fictional']);
    expect(db.reads, hasLength(2));
    expect(db.reads.first.path, '$root/content');
    expect(db.reads.first.filters, {
      'status': 'published',
      'kind': ['routine', 'routine_v2']
    });
    expect(db.reads.first.source, Source.server);
  });
  test(
      'actual adapter uses scoped published server pages and exact filtered ID lookup',
      () async {
    final db = _Firestore();
    final auth = _Auth();
    final scope = SessionScope(userId: 'member', organizationId: 'org');
    final repository = FirebasePublishedRoutineRepository(
        scope: scope,
        firestore: db,
        auth: auth,
        pageSize: 2,
        activeScope: () => scope);
    final first = await repository.loadPage();
    expect(first.items.map((r) => r.id), ['a', 'b']);
    expect(first.nextCursor, 'b');
    final next = await repository.loadPage(afterId: first.nextCursor);
    expect(next.items.single.id, 'c');
    expect(next.nextCursor, isNull);
    expect(await repository.loadById('draft'), isNull);
    expect((await repository.loadById('b'))?.title, 'B');
    expect(db.reads.last.filters.keys, everyElement(isA<String>()));
    expect(db.reads.last.ordered, isTrue);
    expect(db.reads.last.from, 'b');
    for (final read in db.reads) {
      expect(read.path, 'orgs/org/content');
      expect(read.source, Source.server);
      expect(read.filters['status'], 'published');
      expect(read.filters['kind'], ['routine', 'routine_v2']);
    }
    expect(db.reads.first.limit, 3);
    expect(db.reads.first.ordered, isTrue);
    expect(db.reads.any((read) => read.after == 'b'), true);
  });
  test('actual adapter rejects stale post-read account and organization state',
      () async {
    final db = _Firestore()..delay = Completer<void>();
    final auth = _Auth();
    final scope = SessionScope(userId: 'member', organizationId: 'org');
    SessionScope? active = scope;
    final repository = FirebasePublishedRoutineRepository(
        scope: scope, firestore: db, auth: auth, activeScope: () => active);
    final request = repository.loadPage();
    active = SessionScope(userId: 'member', organizationId: 'other');
    db.delay!.complete();
    await expectLater(request, throwsStateError);
    auth.signedIn = false;
    await expectLater(repository.loadById('a'), throwsStateError);
  });
  test(
      'v2 deterministic successor on another page replaces discovery but explicit original survives',
      () async {
    final db = _Firestore();
    final v2 = document('Upgraded')
      ..['schemaVersion'] = 2
      ..['kind'] = 'routine_v2';
    v2['exercises'] = [
      {
        'exerciseId': 'exercise',
        'entryId': 'row',
        'executionMode': 'legacyManual',
        'name': 'Fixture',
        'sets': 3,
        'reps': 8,
        'restSeconds': 60,
        'dayNumber': 1
      }
    ];
    db.documents['orgs/org/content/routine_v2_blueprint'] = v2;
    final scope = SessionScope(userId: 'member', organizationId: 'org');
    final repository = FirebasePublishedRoutineRepository(
        scope: scope,
        firestore: db,
        auth: _Auth(),
        pageSize: 1,
        activeScope: () => scope);
    final page = await repository.loadPage();
    expect(page.items.single.id, 'routine_v2_blueprint');
    expect(page.nextCursor, 'a');
    expect((await repository.loadById('a'))!.schemaVersion, 1);
  });
  test(
      'unpublished successor retains original and malformed published successor fails loudly',
      () async {
    final db = _Firestore();
    final scope = SessionScope(userId: 'member', organizationId: 'org');
    final repository = FirebasePublishedRoutineRepository(
        scope: scope,
        firestore: db,
        auth: _Auth(),
        pageSize: 1,
        activeScope: () => scope);
    db.documents['orgs/org/content/routine_v2_blueprint'] =
        document('Draft', status: 'draft');
    expect((await repository.loadPage()).items.single.id, 'a');
    db.documents['orgs/org/content/routine_v2_blueprint'] = {
      'schemaVersion': 2,
      'kind': 'routine_v2',
      'status': 'published',
      'sourceBlueprintId': 'blueprint'
    };
    await expectLater(repository.loadPage(), throwsFormatException);
  });
}
