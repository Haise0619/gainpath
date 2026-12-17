// Firestore interfaces are faked only in this isolated test; no SDK I/O occurs.
// ignore_for_file: subtype_of_sealed_class

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_data/gainpath_data.dart';
import 'package:gainpath_mobile/infrastructure/firebase/firebase_auth_gateway.dart';

class _User extends Fake implements User {
  _User(this.uid, this.events);
  @override
  final String uid;
  final List<String> events;
  Future<void> Function(bool force)? onToken;
  @override
  String get email => 'member@example.invalid';
  @override
  String get displayName => 'Member';
  @override
  bool get emailVerified => false;
  @override
  Future<void> updateDisplayName(String? name) async {
    events.add('name');
  }

  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async {
    events.add('token:$forceRefresh');
    await onToken?.call(forceRefresh);
    return 'test-token';
  }
}

class _Credential extends Fake implements UserCredential {
  _Credential(this.user);
  @override
  final User user;
}

class _Auth extends Fake implements FirebaseAuth {
  _Auth(this.user);
  User? user;
  FirebaseAuthException? createFailure;
  @override
  User? get currentUser => user;
  @override
  Future<UserCredential> createUserWithEmailAndPassword(
          {required String email, required String password}) async =>
      createFailure == null ? _Credential(user!) : throw createFailure!;
  @override
  Future<UserCredential> signInWithEmailAndPassword(
          {required String email, required String password}) async =>
      _Credential(user!);
}

class _Store extends Fake implements FirebaseFirestore {
  bool missingUser = false;
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _Collection(path, this);
}

class _Collection extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  _Collection(this.path, this.store);
  final _Store store;
  @override
  final String path;
  @override
  DocumentReference<Map<String, dynamic>> doc([String? id]) =>
      _Document('$path/$id', store);
}

class _Document extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  _Document(this.path, this.store);
  final _Store store;
  @override
  final String path;
  @override
  CollectionReference<Map<String, dynamic>> collection(String name) =>
      _Collection('$path/$name', store);
  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get(
          [GetOptions? options]) async =>
      _Snapshot(path, store);
}

class _Snapshot extends Fake implements DocumentSnapshot<Map<String, dynamic>> {
  _Snapshot(this.path, this.store);
  final _Store store;
  final String path;
  @override
  Map<String, dynamic>? data() {
    if (path.startsWith('datasetAssignments/') ||
        (store.missingUser && path.startsWith('users/'))) {
      return null;
    }
    return {
      'organizationId': 'org',
      'role': 'member',
      'status': 'active',
      'branchIds': <String>[]
    };
  }
}

void main() {
  late List<String> events;
  late _User user;
  late _Auth auth;
  setUp(() {
    events = [];
    user = _User('member', events);
    auth = _Auth(user);
  });
  Future<FirebaseAuthUser> register(FlutterFirebaseAuthGateway gateway) =>
      gateway.register(
          email: 'member@example.invalid',
          password: 'fixture-only',
          name: ' Member ');
  FlutterFirebaseAuthGateway gateway(
          Future<void> Function(Map<String, dynamic>) provision) =>
      FlutterFirebaseAuthGateway(
          auth: auth, firestore: _Store(), provisionRegistration: provision);
  test(
      'registration waits for current token before callable and sends no credentials',
      () async {
    final result = await register(gateway((request) async {
      events.add('provision');
      expect(request, {'schemaVersion': 1, 'displayName': 'Member'});
    }));
    expect(result.userId, 'member');
    expect(events, ['name', 'token:false', 'provision']);
  });
  test('unauthenticated callable refreshes matching user and retries once',
      () async {
    var calls = 0;
    final result = await register(gateway((_) async {
      events.add('provision');
      if (++calls == 1) {
        throw FirebaseFunctionsException(
            message: 'fixture', code: 'unauthenticated');
      }
    }));
    expect(result.userId, 'member');
    expect(events,
        ['name', 'token:false', 'provision', 'token:true', 'provision']);
  });
  test('persistent unauthenticated stops after one retry preserving account',
      () async {
    var calls = 0;
    await expectLater(register(gateway((_) async {
      calls++;
      throw FirebaseFunctionsException(
          message: 'fixture', code: 'unauthenticated');
    })), throwsA(isA<AuthException>()));
    expect(calls, 2);
    expect(auth.currentUser, same(user));
  });
  test('permission denied is never retried or treated as auth handoff',
      () async {
    var calls = 0;
    await expectLater(register(gateway((_) async {
      calls++;
      throw FirebaseFunctionsException(
          message: 'fixture', code: 'permission-denied');
    })), throwsA(isA<AuthException>()));
    expect(calls, 1);
    expect(events, ['name', 'token:false']);
  });
  test('account switch during forced refresh prevents retry', () async {
    var calls = 0;
    user.onToken = (force) async {
      if (force) auth.user = _User('other', events);
    };
    await expectLater(register(gateway((_) async {
      calls++;
      throw FirebaseFunctionsException(
          message: 'fixture', code: 'unauthenticated');
    })), throwsA(isA<AuthException>()));
    expect(calls, 1);
    expect(auth.currentUser!.uid, 'other');
  });
  test('account signout during initial token read prevents callable', () async {
    var calls = 0;
    user.onToken = (_) async {
      auth.user = null;
    };
    await expectLater(register(gateway((_) async {
      calls++;
    })), throwsA(isA<AuthException>()));
    expect(calls, 0);
  });

  test(
      'sign in retries missing membership setup with the same signed in account',
      () async {
    final store = _Store()..missingUser = true;
    var calls = 0;
    final gateway = FlutterFirebaseAuthGateway(
        auth: auth,
        firestore: store,
        provisionRegistration: (_) async {
          calls++;
          store.missingUser = false;
        });
    final result = await gateway.signIn(
        email: 'member@example.invalid', password: 'fixture-only');
    expect(result.userId, 'member');
    expect(calls, 1);
    expect(result.emailVerified, false);
    expect(events, ['token:false']);
  });
  test(
      'duplicate registration offers sign in recovery without taking over existing account',
      () async {
    auth.createFailure = FirebaseAuthException(code: 'email-already-in-use');
    var calls = 0;
    await expectLater(register(gateway((_) async {
      calls++;
    })),
        throwsA(isA<AuthException>().having((e) => e.message, 'recovery',
            contains('Sign in with the same email and password'))));
    expect(calls, 0);
    expect(events, isEmpty);
  });
}
