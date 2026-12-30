import '../models/health_metric.dart';

/// Weight unit conversion. Stored values are never rewritten; conversion only
/// happens when values are displayed or compared.
abstract final class WeightConversion {
  static const double _lbPerKg = 2.2046226218;

  static double convert(double value, WeightUnit from, WeightUnit to) {
    if (from == to) return value;
    return switch (to) {
      WeightUnit.lb => value * _lbPerKg,
      WeightUnit.kg => value / _lbPerKg,
    };
  }

  static double toKg(double value, WeightUnit from) =>
      convert(value, from, WeightUnit.kg);
}
