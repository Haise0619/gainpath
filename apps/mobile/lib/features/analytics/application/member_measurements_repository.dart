import 'dart:math';
import 'package:gainpath_domain/analytics.dart';

abstract interface class MeasurementDraftStore {
  Future<Map<String, dynamic>?> read(String key);
  Future<void> write(String key, Map<String, dynamic>? value);
}

typedef MeasurementCall = Future<Map<String, dynamic>> Function(
    Map<String, dynamic> data);

class MemberMeasurementsRepository {
  MemberMeasurementsRepository(
      {required this.organizationId,
      required this.isCurrent,
      required this.call,
      required this.drafts,
      DateTime Function()? clock,
      String Function()? newId})
      : clock = clock ?? DateTime.now,
        newId = newId ?? _id;
  final String organizationId;
  final bool Function() isCurrent;
  final MeasurementCall call;
  final MeasurementDraftStore drafts;
  final DateTime Function() clock;
  final String Function() newId;
  static String _id() => List.generate(16,
          (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'))
      .join();
  void _check() {
    if (!isCurrent()) {
      throw StateError('Your account session changed. Sign in again.');
    }
  }

  Map<String, dynamic> _base(String action) =>
      {'schemaVersion': 1, 'organizationId': organizationId, 'action': action};
  static int parseWeight(String value) {
    final text = value.trim();
    if (!RegExp(r'^\d{2,3}(\.\d)?$').hasMatch(text)) {
      throw const FormatException('Enter 35–160 kg, with at most one decimal.');
    }
    final grams = (double.parse(text) * 1000).round();
    if (grams < 35000 || grams > 160000) {
      throw const FormatException('Enter 35–160 kg.');
    }
    return grams;
  }

  Future<Map<String, dynamic>?> pending(String key) async {
    _check();
    final d = await drafts.read(key);
    _check();
    return d;
  }

  Future<Map<String, dynamic>> save(
      {required String key,
      String? workoutId,
      int? weightGrams,
      DateTime? measuredAt,
      int? effort,
      String? note}) async {
    _check();
    final cleanNote = note?.trim();
    if (weightGrams == null &&
        effort == null &&
        (cleanNote == null || cleanNote.isEmpty)) {
      throw const FormatException('Enter a value or skip.');
    }
    if (weightGrams != null &&
        (weightGrams < 35000 ||
            weightGrams > 160000 ||
            measuredAt == null ||
            measuredAt.isAfter(clock()))) {
      throw const FormatException('Check the weight and measurement date.');
    }
    if (effort != null && (effort < 1 || effort > 10) ||
        cleanNote != null && cleanNote.length > 500) {
      throw const FormatException('Check difficulty and note.');
    }
    final existing = await pending(key);
    if (existing != null) {
      throw StateError(
          'A pending save exists. Retry that saved request first.');
    }
    final data = <String, dynamic>{
      ..._base(workoutId == null ? 'record' : 'checkIn'),
      'requestId': newId(),
      if (workoutId != null) 'workoutId': workoutId,
      if (weightGrams != null) 'weightGrams': weightGrams,
      if (weightGrams != null)
        'measuredAtMillis': measuredAt!.millisecondsSinceEpoch,
      if (effort != null) 'effort': effort,
      if (cleanNote != null && cleanNote.isNotEmpty) 'note': cleanNote
    };
    await drafts.write(key, data);
    _check();
    return _send(key, data);
  }

  Future<Map<String, dynamic>> retry(String key) async {
    final data = await pending(key);
    if (data == null) throw StateError('No pending measurement save.');
    return _send(key, data);
  }

  Future<Map<String, dynamic>> _send(
      String key, Map<String, dynamic> data) async {
    _check();
    final result = await call(data);
    _check();
    if (result['schemaVersion'] != 1) {
      throw const FormatException('Unconfirmed measurement response.');
    }
    final measurement = result['measurement'], checkIn = result['checkIn'];
    if (data['weightGrams'] != null &&
            (measurement is! Map || measurement['id'] != data['requestId']) ||
        data['action'] == 'checkIn' &&
            (checkIn is! Map || checkIn['workoutId'] != data['workoutId'])) {
      throw const FormatException('Unconfirmed measurement response.');
    }
    await drafts.write(key, null);
    _check();
    return result;
  }

  Future<bool> hasCheckIn(String workoutId) async =>
      await checkIn(workoutId) != null;

  Future<Map<String, dynamic>?> checkIn(String workoutId) async {
    _check();
    final result =
        await call({..._base('checkInStatus'), 'workoutId': workoutId});
    _check();
    if (result['schemaVersion'] != 1) {
      throw const FormatException('Invalid check-in response.');
    }
    final value = result['checkIn'];
    if (value == null) return null;
    if (value is! Map || value['workoutId'] != workoutId) {
      throw const FormatException('Invalid check-in identity.');
    }
    return Map<String, dynamic>.unmodifiable(Map<String, dynamic>.from(value));
  }

  Future<({List<MemberMeasurement> entries, Map<String, dynamic>? before})>
      page({Map<String, dynamic>? before}) async {
    _check();
    final result =
        await call({..._base('list'), if (before != null) 'before': before});
    _check();
    if (result['schemaVersion'] != 1 || result['measurements'] is! List) {
      throw const FormatException('Invalid measurement history.');
    }
    final entries = (result['measurements'] as List)
        .map((r) =>
            MemberMeasurement.fromJson(Map<String, dynamic>.from(r as Map)))
        .toList();
    return (
      entries: entries,
      before: result['nextBefore'] == null
          ? null
          : Map<String, dynamic>.from(result['nextBefore'] as Map)
    );
  }
}
