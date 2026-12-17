import 'package:firebase_core/firebase_core.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:gainpath_domain/identity.dart';
import 'package:gainpath_data/coach_direct_reads.dart';
import 'firebase_coach_direct_reads.dart';
import 'firebase_function_transport.dart';

/// Private, scoped review access. Document bytes never use download URLs.
class CoachCertificationAdminAdapter {
  CoachCertificationAdminAdapter(this.repository,
      {CoachDirectReads? directReads})
      : _providedDirectReads = directReads {
    if (directReads != null && directReads.scope != repository.scope) {
      throw const CoachRepositoryException('permission-denied');
    }
  }
  final CoachProfileAdminRepository repository;
  final CoachDirectReads? _providedDirectReads;
  late final CoachDirectReads? _directReads = _providedDirectReads ??
      (directCoachReadsEnabled && repository.scope.datasetScope == null
          ? firebaseCoachDirectReads(
              scope: repository.scope,
              checkSession: () {},
              refreshScope: _refreshReadScope,
            )
          : null);
  Future<void> _check() async {
    if (!await repository.canManageDirectory()) {
      throw const CoachRepositoryException('permission-denied');
    }
  }

  Future<void> _refreshReadScope() async {
    await _check();
    await firebaseScopedCallable(
      repository.scope,
      'saveCoachAccountSettingsCommand',
    ).call({
      'schemaVersion': 1,
      'organizationId': repository.scope.organizationId,
      'action': 'refreshReadScope',
    });
  }

  Future<Map<String, dynamic>> load(String coachId,
      {String? afterId, String? certificationId}) async {
    await _check();
    try {
      final direct = _directReads;
      if (direct != null) {
        final result = await direct.loadCertifications(
            coachId: coachId,
            afterId: afterId,
            certificationId: certificationId);
        await _check();
        return result;
      }
      final result = await firebaseScopedCallable(
              repository.scope, 'getCoachCertificationsCommand')
          .call({
        'schemaVersion': 1,
        'organizationId': repository.scope.organizationId,
        'coachId': coachId,
        if (afterId != null) 'afterId': afterId,
        if (certificationId != null) 'certificationId': certificationId,
      });
      await _check();
      return Map<String, dynamic>.from(result.data as Map);
    } on FirebaseFunctionsException catch (e) {
      throw CoachRepositoryException(e.code, e.message);
    } on FirebaseException catch (e) {
      throw CoachRepositoryException(e.code, e.message);
    }
  }

  Future<Uint8List> bytes(
      String coachId, Map<String, dynamic> certification) async {
    await _check();
    final path = certification['storagePath'];
    if (!isPrivateCertificationPath(
        path, repository.scope.organizationId, coachId)) {
      throw const CoachRepositoryException('invalid-argument');
    }
    try {
      final result = await firebaseScopedCallable(repository.scope, 'branchManagementCommand',
        options: HttpsCallableOptions(timeout: const Duration(seconds: 45))).call({
          'action': 'coachCertificationDocument',
          'organizationId': repository.scope.organizationId,
          'coachId': coachId,
          'certificationId': certification['id'],
          'expectedRevision': certification['revision'],
        });
      await _check();
      return decodePrivateCertificationDocument(Map<String,dynamic>.from(result.data as Map));
    } on FirebaseFunctionsException catch (e) {
      throw CoachRepositoryException(e.code, e.message);
    }
  }

  Future<void> review(
      {required String coachId,
      required Map<String, dynamic> certification,
      required String decision,
      required String reason,
      required String requestId}) async {
    await _check();
    if (decision == 'reject' && reason.trim().isEmpty) {
      throw const CoachRepositoryException('invalid-argument',
          'A reason is required to reject a certification.');
    }
    try {
      await firebaseScopedCallable(
              repository.scope, 'reviewCoachCertificationCommand')
          .call({
        'schemaVersion': 1,
        'organizationId': repository.scope.organizationId,
        'coachId': coachId,
        'certificationId': certification['id'],
        'expectedRevision': certification['revision'],
        'decision': decision,
        'requestId': requestId,
        if (reason.trim().isNotEmpty) 'reason': reason.trim(),
      });
      await _check();
    } on FirebaseFunctionsException catch (e) {
      throw CoachRepositoryException(e.code, e.message);
    } on FirebaseException catch (e) {
      throw CoachRepositoryException(e.code, e.message);
    }
  }
}

bool isPrivateCertificationPath(
        Object? path, String organizationId, String coachId) =>
    path is String &&
    RegExp('^orgs/${RegExp.escape(organizationId)}/coachCertifications/${RegExp.escape(coachId)}/[a-f0-9]{32}\$')
        .hasMatch(path);

Uint8List createFictionalCredentialPdf(String title, {String? coachName}) {
  final name = coachName ?? 'Demonstration Coach';
  final text =
      'DEMO ONLY - Fictional educational credential for $name. Not a real professional qualification.';
  final stream = 'BT /F1 12 Tf 32 740 Td ($text) Tj ET';
  final streamBytes = ascii.encode(stream);
  final bodies = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    '<< /Length ${streamBytes.length} >>\nstream\n$stream\nendstream',
  ];
  final offsets = <int>[];
  var out = '%PDF-1.4\n';
  for (var i = 0; i < bodies.length; i++) {
    offsets.add(out.length);
    out += '${i + 1} 0 obj\n${bodies[i]}\nendobj\n';
  }
  final start = out.length;
  out += 'xref\n0 6\n0000000000 65535 f \n';
  for (final n in offsets) {
    out += '${n.toString().padLeft(10, '0')} 00000 n \n';
  }
  out += 'trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n$start\n%%EOF\n';
  return Uint8List.fromList(ascii.encode(out));
}

Uint8List decodePrivateCertificationDocument(Map<String,dynamic> data) {
  final encoded=data['bytesBase64'];
  if(encoded is! String || encoded.isEmpty || encoded.length>6990508 ||
      !['application/pdf','image/jpeg','image/png'].contains(data['contentType'])) {
    throw const CoachRepositoryException('failed-precondition','Invalid private document response.');
  }
  try {
    final bytes=base64Decode(encoded);
    if(bytes.isEmpty || bytes.length>5*1024*1024) throw const FormatException();
    return bytes;
  } on FormatException {
    throw const CoachRepositoryException('failed-precondition','Invalid private document response.');
  }
}
