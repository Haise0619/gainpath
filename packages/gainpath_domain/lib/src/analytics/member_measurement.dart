class MemberMeasurement {
  const MemberMeasurement(
      {required this.id,
      required this.weightGrams,
      required this.measuredAtMillis,
      required this.recordedAtMillis,
      this.sourceWorkoutId});
  final String id;
  final String? sourceWorkoutId;
  final int weightGrams, measuredAtMillis, recordedAtMillis;
  double get weightKg => weightGrams / 1000;
  factory MemberMeasurement.fromJson(Map<String, dynamic> data) {
    final id = data['id'],
        weight = data['weightGrams'],
        measured = data['measuredAtMillis'],
        recorded = data['recordedAtMillis'],
        sourceWorkout = data['sourceWorkoutId'];
    if (sourceWorkout != null &&
        (sourceWorkout is! String ||
            !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(sourceWorkout))) {
      throw const FormatException('Invalid workout reference.');
    }
    if (id is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(id) ||
        weight is! int ||
        weight < 35000 ||
        weight > 160000 ||
        measured is! int ||
        measured < 1 ||
        recorded is! int ||
        recorded < measured) {
      throw const FormatException('Invalid measurement record.');
    }
    return MemberMeasurement(
        id: id,
        weightGrams: weight,
        measuredAtMillis: measured,
        recordedAtMillis: recorded,
        sourceWorkoutId: sourceWorkout as String?);
  }
}
