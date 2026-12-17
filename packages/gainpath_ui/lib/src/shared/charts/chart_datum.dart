import 'package:flutter/foundation.dart';

@immutable
class ChartDatum {
  const ChartDatum(
      {required this.categoryLabel,
      required this.seriesLabel,
      required this.value,
      this.unit = '',
      this.decimalPlaces = 0,
      this.denominator});
  final String categoryLabel, seriesLabel, unit;
  final num? value, denominator;
  final int decimalPlaces;
  String get formattedValue {
    if (value == null || !value!.isFinite) return 'Unavailable';
    final number = value!.toStringAsFixed(decimalPlaces);
    final amount = unit == 'MYR'
        ? 'MYR $number'
        : unit == '%'
            ? '$number%'
            : '$number${unit.isEmpty ? '' : ' $unit'}';
    return denominator == null ? amount : '$amount / $denominator';
  }

  String get description => '$categoryLabel · $seriesLabel: $formattedValue';
}
