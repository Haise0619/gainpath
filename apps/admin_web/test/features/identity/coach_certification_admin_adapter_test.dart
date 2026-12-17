import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_domain/identity.dart';
import 'package:gainpath_admin_web/infrastructure/firebase/coach_certification_admin_adapter.dart';
void main() {
  test('server preview decodes private bytes with strict size and type guards', () {
    final result={'contentType':'application/pdf','bytesBase64':base64Encode(utf8.encode('%PDF-1.4 fixture'))};
    expect(utf8.decode(decodePrivateCertificationDocument(result)), '%PDF-1.4 fixture');
    for(final invalid in [<String,dynamic>{}, {...result,'contentType':'text/html'}, {...result,'bytesBase64':'***'}, {...result,'bytesBase64':''}, {...result,'bytesBase64':'x' * 6990510}]) {
      expect(()=>decodePrivateCertificationDocument(invalid), throwsA(isA<CoachRepositoryException>()));
    }
  });
  test(
      'private certification bytes stay in the selected organization and Coach',
      () {
    const id = '0123456789abcdef0123456789abcdef';
    expect(
        isPrivateCertificationPath(
            'orgs/org/coachCertifications/coach/$id', 'org', 'coach'),
        isTrue);
    for (final path in [
      'orgs/other/coachCertifications/coach/$id',
      'orgs/org/coachCertifications/other/$id',
      'orgs/org/coachCertifications/coach/../$id',
      'https://example.com/$id',
      'orgs/org/coachCertifications/coach/$id/extra',
      null,
    ]) {
      expect(isPrivateCertificationPath(path, 'org', 'coach'), isFalse);
    }
  });
}
