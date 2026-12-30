import '../models/health_metric.dart';
import 'unit_conversion.dart';

/// Ranges used to group a BMI value. They describe the number only. BMI is a
/// general screening figure and says nothing about an individual's health.
enum BmiBand {
  below('Below 18.5'),
  middle('18.5 to 24.9'),
  above('25 to 29.9'),
  high('30 or above');

  const BmiBand(this.rangeLabel);
  final String rangeLabel;
}

class BmiResult {
  const BmiResult(this.value, this.band);
  final double value;
  final BmiBand band;
}

abstract final class BmiCalculator {
  /// Null when either input is missing or not positive.
  static BmiResult? calculate({
    required double? weight,
    required WeightUnit weightUnit,
    required double? heightCm,
  }) {
    if (weight == null || heightCm == null) return null;
    if (weight <= 0 || heightCm <= 0) return null;
    final meters = heightCm / 100;
    final bmi = WeightConversion.toKg(weight, weightUnit) / (meters * meters);
    return BmiResult(bmi, bandFor(bmi));
  }

  static BmiBand bandFor(double bmi) {
    // Compare the rounded value so the band always matches the displayed one.
    final v = double.parse(bmi.toStringAsFixed(1));
    if (v < 18.5) return BmiBand.below;
    if (v < 25) return BmiBand.middle;
    if (v < 30) return BmiBand.above;
    return BmiBand.high;
  }
}
