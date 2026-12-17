import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:gainpath_data/gainpath_data.dart';
import 'package:gainpath_domain/gainpath_domain.dart' show AuthSignInCancelled;
import 'package:google_sign_in/google_sign_in.dart';
import 'firebase_function_transport.dart';

String firebaseAuthFailureMessage(String code) => switch (code) {
      'invalid-credential' ||
      'wrong-password' ||
      'user-not-found' =>
        'Email or password is incorrect.',
      'email-already-in-use' => 'This email is already registered.',
      'invalid-email' => 'Enter a valid email address.',
      'weak-password' => 'Choose a stronger password.',
      'network-request-failed' =>
        'Could not reach Firebase. Check your internet connection and retry.',
      'too-many-requests' => 'Too many attempts. Wait a while and try again.',
      'user-disabled' => 'This account is disabled. Contact gym staff.',
      'user-token-expired' ||
      'invalid-user-token' =>
        'Your session has expired. Sign in again.',
      'operation-not-allowed' =>
        'Email and password sign-in is not enabled for this Firebase project.',
      _ => 'Unable to complete authentication. Please try again.',
    };

Map<String, Object?> membershipClaims({
  required Map<String, Object?> userData,
  required Map<String, Object?> memberData,
}) {
  final organizationId = userData['organizationId'];
  if (organizationId is! String ||
      organizationId.trim().isEmpty ||
      memberData['organizationId'] != organizationId) {
    throw StateError('The account has no active organization membership.');
  }
  final lifecycleData = userData['accountLifecycle'];
  final lifecycle = lifecycleData == null
      ? 'active'
      : lifecycleData is Map
          ? lifecycleData['state']
          : null;
  final status = memberData['status'];
  if (status == 'suspended' || userData['status'] == 'suspended') {
    throw const AuthException('This account is suspended. Contact gym staff.');
  }
  if (lifecycle == 'pendingDeletion' &&
      status == 'pendingDeletion' &&
      memberData['role'] == 'member') {
    return {
      'organizationId': organizationId,
      'role': memberData['role'],
      'status': status,
      'branchIds': memberData['branchIds'],
      'accountLifecycleState': 'pendingDeletion',
    };
  }
  if (lifecycle != 'active' ||
      status != 'active' ||
      (userData['status'] != null && userData['status'] != 'active')) {
    throw const AuthException(
        'This account has an unavailable or inconsistent membership. Contact gym staff.');
  }
  return {
    'organizationId': organizationId,
    'role': memberData['role'],
    'status': memberData['status'],
    'branchIds': memberData['branchIds'],
  };
}

class FlutterFirebaseAuthGateway
    implements
        FirebaseAuthGateway,
        FirebaseAuthSessionGateway,
        FirebaseGoogleAuthGateway {
  FlutterFirebaseAuthGateway({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
    Future<void> Function(Map<String, dynamic>)? provisionRegistration,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance,
        _functions = functions,
        _provisionRegistration = provisionRegistration;

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final FirebaseFunctions? _functions;
  final Future<void> Function(Map<String, dynamic>)? _provisionRegistration;
  final Set<String> _suppressedRegistrationUsers = <String>{};
  bool _authMutationInProgress = false;
  static Future<void>? _googleInitialization;

  @override
  bool get supportsGoogleSignIn =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<FirebaseAuthUser> signInWithGoogle({required bool registering}) async {
    _authMutationInProgress = true;
    try {
      final google = GoogleSignIn.instance;
      await (_googleInitialization ??= google.initialize());
      final account = await google.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const AuthException(
            'Google could not verify your account. Try again.');
      }
      final credential = await _auth.signInWithCredential(
        GoogleAuthProvider.credential(idToken: idToken),
      );
      final user = credential.user!;
      _suppressedRegistrationUsers.remove(user.uid);
      return await _resolveUser(
        user,
        provisionIfMissing: registering && user.emailVerified,
        googleSignIn: true,
      );
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) {
        throw const AuthSignInCancelled();
      }
      throw AuthException(switch (error.code) {
        GoogleSignInExceptionCode.clientConfigurationError ||
        GoogleSignInExceptionCode.providerConfigurationError =>
          'Google sign-in is unavailable. Use email sign-in or contact gym staff.',
        _ => 'Unable to connect to Google. Try again.',
      });
    } on FirebaseAuthException catch (error) {
      throw AuthException(switch (error.code) {
        'account-exists-with-different-credential' =>
          'This email already has an account. Sign in with your existing method.',
        'operation-not-allowed' =>
          'Google sign-in is unavailable. Use email sign-in or contact gym staff.',
        'invalid-credential' =>
          'Google could not verify your account. Try again.',
        _ => firebaseAuthFailureMessage(error.code),
      });
    } on FirebaseException catch (error) {
      throw AuthException(error.code == 'permission-denied'
          ? 'This account cannot access its gym membership. Contact gym staff.'
          : 'Could not reach your account. Check your connection and retry.');
    } on StateError catch (error) {
      throw AuthException(error.message.toString());
    } finally {
      _authMutationInProgress = false;
    }
  }

  @override
  Stream<FirebaseAuthUser?> get userChanges =>
      _auth.authStateChanges().asyncExpand((user) {
        if (_authMutationInProgress ||
            (user != null && _suppressedRegistrationUsers.contains(user.uid))) {
          return const Stream<FirebaseAuthUser?>.empty();
        }
        return Stream.fromFuture(_resolveNullableUser(user));
      });

  @override
  Future<FirebaseAuthUser> signIn({
    required String email,
    required String password,
  }) async {
    _authMutationInProgress = true;
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = credential.user!;
      _suppressedRegistrationUsers.remove(user.uid);
      return await _resolveUser(user, provisionIfMissing: true);
    } on AuthException {
      rethrow;
    } on StateError catch (error) {
      throw AuthException(error.message.toString());
    } on FirebaseAuthException catch (error) {
      throw AuthException(firebaseAuthFailureMessage(error.code));
    } on FirebaseException catch (error) {
      throw AuthException(error.code == 'permission-denied'
          ? 'This account cannot access its gym membership. Contact gym staff.'
          : 'Could not reach your account. Check your connection and retry.');
    } finally {
      _authMutationInProgress = false;
    }
  }

  @override
  Future<FirebaseAuthUser> register({
    required String email,
    required String password,
    required String name,
  }) async {
    _authMutationInProgress = true;
    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = credential.user!;
      _suppressedRegistrationUsers.add(user.uid);
      try {
        await user.updateDisplayName(name.trim());
      } on FirebaseAuthException {
        // Membership stores the submitted name even if the optional Auth
        // profile update is temporarily unavailable.
      }
      await _provision(user, name.trim());
      return await _resolveUser(user);
    } on AuthException catch (error) {
      if (_auth.currentUser != null) {
        throw AuthException(
            '${error.message} Your account may already exist. Sign in with the same email and password to retry setup.');
      }
      rethrow;
    } on StateError catch (error) {
      throw AuthException(
          '${error.message} Sign in with the same email and password to retry setup.');
    } on FirebaseAuthException catch (error) {
      throw AuthException(error.code == 'email-already-in-use'
          ? 'This email is already registered. Sign in with the same email and password to retry account setup.'
          : firebaseAuthFailureMessage(error.code));
    } on FirebaseException catch (error) {
      throw AuthException(error.code == 'permission-denied'
          ? 'Account setup was denied. Contact gym staff.'
          : 'Could not finish account setup. Check your connection and retry.');
    } finally {
      _authMutationInProgress = false;
    }
  }

  @override
  Future<void> sendEmailVerification() async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const AuthException(
          'Sign in again to request a verification link.');
    }
    try {
      await user.sendEmailVerification();
    } on FirebaseAuthException catch (error) {
      throw AuthException(firebaseAuthFailureMessage(error.code));
    }
  }

  @override
  Future<FirebaseAuthUser?> restoreUser() async {
    final user = _auth.currentUser;
    if (user == null) return null;
    try {
      await user.reload();
      final refreshed = _auth.currentUser;
      if (refreshed == null || refreshed.uid != user.uid) {
        throw const AuthException('Your session changed. Sign in again.');
      }
      final token = await refreshed.getIdTokenResult(true);
      final googleSignIn = token.signInProvider == 'google.com';
      return await _resolveUser(refreshed,
          provisionIfMissing: !googleSignIn, googleSignIn: googleSignIn);
    } on FirebaseAuthException catch (error) {
      if (error.code == 'network-request-failed') {
        throw const FirebaseAuthRefreshUnavailable(
            'Could not reload your account. Check your connection and retry.');
      }
      throw AuthException(firebaseAuthFailureMessage(error.code));
    } on FirebaseException catch (error) {
      if (error.code == 'unavailable' ||
          error.code == 'deadline-exceeded' ||
          error.code == 'network-request-failed') {
        throw const FirebaseAuthRefreshUnavailable(
            'Could not reload your account. Check your connection and retry.');
      }
      throw const AuthException(
          'Could not reload your account. Check your connection and retry.');
    } on StateError catch (error) {
      throw AuthException(error.message.toString());
    }
  }

  @override
  Future<void> signOut() async {
    _suppressedRegistrationUsers.clear();
    await _auth.signOut();
    final initialization = _googleInitialization;
    if (initialization != null) {
      try {
        await initialization;
        await GoogleSignIn.instance.signOut();
      } on GoogleSignInException {
        // Firebase has already cleared the application session.
      }
    }
  }

  Future<FirebaseAuthUser?> _resolveNullableUser(User? user) async =>
      user == null ? null : _resolveUser(user);

  Future<FirebaseAuthUser> _resolveUser(
    User user, {
    bool provisionIfMissing = false,
    bool googleSignIn = false,
  }) async {
    final email = user.email;
    if (email == null || email.isEmpty) {
      throw StateError('The authenticated account has no email address.');
    }
    // Only absence/Rules denial falls back to ordinary membership resolution.
    // A found assignment must complete protected authorization before any
    // canonical lookup or registration provisioning can occur.
    Map<String, dynamic>? assignment;
    try {
      assignment = (await _firestore
              .collection('datasetAssignments')
              .doc(user.uid)
              .get(const GetOptions(source: Source.server)))
          .data();
    } on FirebaseException catch (error) {
      if (error.code != 'permission-denied') rethrow;
    }
    if (assignment != null) {
      final response = await firebaseCallable('fypDatasetSessionCommand',
              functions: _functions)
          .call<Object?>({'schemaVersion': 1});
      final session = FypDatasetSession.fromResponse(response.data);
      if (googleSignIn && session.member['role'] != 'member') {
        throw const AuthException('Google sign-in is available to members.');
      }
      return FirebaseAuthUser(
          userId: user.uid,
          email: email,
          displayName: session.member['displayName'] as String?,
          emailVerified: user.emailVerified,
          datasetScope: session.scope,
          claims: {
            'organizationId': session.member['organizationId'],
            'role': session.member['role'],
            'status': session.member['status'],
            'branchIds': session.member['branchIds']
          });
    }
    final userSnapshot =
        await _firestore.collection('users').doc(user.uid).get();
    var userData = userSnapshot.data();
    if (userData == null && provisionIfMissing) {
      await _provision(user, _fallbackDisplayName(user));
      userData =
          (await _firestore.collection('users').doc(user.uid).get()).data();
    }
    if (userData == null && googleSignIn) {
      throw const AuthException(
          'No GainPath membership exists for this Google account. Choose Create an account to sign up with Google.');
    }
    final organizationId = userData?['organizationId'];
    if (userData == null || organizationId is! String) {
      throw StateError('The account has no user assignment.');
    }
    var memberData = (await _firestore
            .collection('orgs')
            .doc(organizationId)
            .collection('members')
            .doc(user.uid)
            .get())
        .data();
    if (memberData == null && provisionIfMissing) {
      await _provision(user, _fallbackDisplayName(user));
      memberData = (await _firestore
              .collection('orgs')
              .doc(organizationId)
              .collection('members')
              .doc(user.uid)
              .get())
          .data();
    }
    if (memberData == null) {
      throw StateError('The account has no organization membership.');
    }
    if (googleSignIn && memberData['role'] != 'member') {
      throw const AuthException('Google sign-in is available to members.');
    }
    return FirebaseAuthUser(
      userId: user.uid,
      email: email,
      displayName: memberData['displayName'] is String
          ? memberData['displayName'] as String
          : userData['displayName'] is String
              ? userData['displayName'] as String
              : null,
      emailVerified: user.emailVerified,
      claims: membershipClaims(
        userData: userData.cast<String, Object?>(),
        memberData: memberData.cast<String, Object?>(),
      ),
    );
  }

  void _checkProvisionUser(User expected) {
    if (_auth.currentUser?.uid != expected.uid) {
      throw const AuthException(
          'Your session changed. Sign in again to retry account setup.');
    }
  }

  Future<void> _invokeProvision(String displayName) async {
    final request = <String, dynamic>{
      'schemaVersion': 1,
      'displayName': displayName
    };
    final injected = _provisionRegistration;
    if (injected != null) {
      await injected(request);
      return;
    }
    await firebaseCallable('provisionMemberRegistration', functions: _functions)
        .call<void>(request);
  }

  Future<void> _provision(User expected, String displayName) async {
    Future<void> tokenReady({bool forceRefresh = false}) async {
      _checkProvisionUser(expected);
      // The callable SDK attaches the Auth token. Never put credentials in data.
      final token = await expected.getIdToken(forceRefresh);
      _checkProvisionUser(expected);
      if (token == null || token.isEmpty) {
        throw const AuthException(
            'Your session could not be verified. Sign in again to retry account setup.');
      }
    }

    try {
      await tokenReady();
      try {
        await _invokeProvision(displayName);
      } on FirebaseFunctionsException catch (error) {
        if (error.code != 'unauthenticated') rethrow;
        // One bounded retry supports Auth-to-callable handoff; all permission
        // checks remain on the callable and any repeated failure stays visible.
        await tokenReady(forceRefresh: true);
        await _invokeProvision(displayName);
      }
      _checkProvisionUser(expected);
    } on FirebaseFunctionsException catch (error) {
      throw AuthException(error.code == 'not-found'
          ? 'Account setup service is not deployed. Contact the project administrator.'
          : 'Account setup failed (${error.code}). Please retry or contact the project administrator.');
    }
  }

  String _fallbackDisplayName(User user) {
    final current = user.displayName?.trim();
    if (current != null && current.isNotEmpty) return current;
    final localPart = (user.email ?? '').split('@').first.trim();
    return localPart.isEmpty ? 'GainPath Member' : localPart;
  }
}
