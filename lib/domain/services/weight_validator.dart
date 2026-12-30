import '../models/health_metric.dart';

/// Input validation for manual weight entries. Returns an error message, or
/// null when the input is valid.
abstract final class WeightValidator {
  static const _kgRange = (min: 20.0, max: 400.0);
  static const _lbRange = (min: 44.0, max: 880.0);

  static double? parse(String raw) =>
      double.tryParse(raw.trim().replaceAll(',', '.'));

  static String? validateValue(String raw, WeightUnit unit) {
    final value = parse(raw);
    if (raw.trim().isEmpty) return 'Enter your weight';
    if (value == null || value.isNaN || value.isInfinite) {
      return 'Enter a valid number';
    }
    final range = unit == WeightUnit.kg ? _kgRange : _lbRange;
    if (value < range.min || value > range.max) {
      return 'Enter a value between ${range.min.round()} and '
          '${range.max.round()} ${unit.label}';
    }
    return null;
  }

  static String? validateDate(DateTime date, DateTime now) {
    final d = DateTime(date.year, date.month, date.day);
    final today = DateTime(now.year, now.month, now.day);
    if (d.isAfter(today)) return 'Date cannot be in the future';
    return null;
  }
}
