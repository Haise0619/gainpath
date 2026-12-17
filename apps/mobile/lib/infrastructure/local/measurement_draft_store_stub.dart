import '../../features/analytics/application/member_measurements_repository.dart';

Future<MeasurementDraftStore> createMeasurementDraftStore(String account) =>
    Future.error(UnsupportedError('Use the mobile app to save measurements.'));
