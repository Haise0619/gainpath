import 'package:firebase_auth/firebase_auth.dart';
import 'package:gainpath_domain/gainpath_domain.dart';
import '../../features/analytics/application/member_measurements_repository.dart';
import '../local/measurement_draft_store.dart';
import 'firebase_function_transport.dart';

Future<MemberMeasurementsRepository> createMemberMeasurements(
    SessionScope scope, bool Function() current) async {
  if (scope.datasetScope != null) {
    throw UnsupportedError(
        'Measurement recording is not available for this dataset.');
  }
  bool authorized() =>
      current() &&
      FirebaseAuth.instance.currentUser?.uid == scope.userId &&
      FirebaseAuth.instance.currentUser?.emailVerified == true;
  if (!authorized()) throw StateError('Sign in to record measurements.');
  final store = await createMeasurementDraftStore(
      '${scope.organizationId}/${scope.userId}');
  return MemberMeasurementsRepository(
      organizationId: scope.organizationId,
      isCurrent: authorized,
      drafts: store,
      call: (data) async {
        final r = await firebaseCallable('memberMeasurementsCommand')
            .call<dynamic>(data);
        return Map<String, dynamic>.from(r.data as Map);
      });
}
