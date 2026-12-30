import '../models/health_metric.dart';

/// Input validation for manual health entries. Each method returns an error
/// message, or null when the input is valid.
abstract final class HealthValidators {
  static double? parse(String raw) =>
      double.tryParse(raw.trim().replaceAll(',', '.'));

  static String? _number(
    String raw, {
    required String empty,
    required double min,
    required double max,
    required String rangeText,
    bool wholeNumber = false,
  }) {
    if (raw.trim().isEmpty) return empty;
    // `8,000` must not silently become 8, so whole numbers take digits only.
    if (wholeNumber && !RegExp(r'^\s*\d+\s*$').hasMatch(raw)) {
      return parse(raw) == null
          ? 'Enter a valid number'
          : 'Enter a whole number using digits only';
    }
    final v = parse(raw);
    if (v == null || v.isNaN || v.isInfinite) return 'Enter a valid number';
    if (v < min || v > max) return rangeText;
    return null;
  }

  static String? steps(String raw) => _number(
    raw,
    empty: 'Enter your steps',
    min: 0,
    max: 100000,
    rangeText: 'Enter a value between 0 and 100,000',
    wholeNumber: true,
  );

  static String? distanceKm(String raw) => _number(
    raw,
    empty: 'Enter a distance',
    min: 0,
    max: 500,
    rangeText: 'Enter a value between 0 and 500 km',
  );

  static String? activeMinutes(String raw) => _number(
    raw,
    empty: 'Enter active minutes',
    min: 0,
    max: 1440,
    rangeText: 'Enter a value between 0 and 1,440',
    wholeNumber: true,
  );

  static String? caloriesBurned(String raw) => _number(
    raw,
    empty: 'Enter calories burned',
    min: 0,
    max: 20000,
    rangeText: 'Enter a value between 0 and 20,000',
    wholeNumber: true,
  );

  static String? bodyFat(String raw) => _number(
    raw,
    empty: 'Enter body fat',
    min: 2,
    max: 70,
    rangeText: 'Enter a value between 2 and 70 %',
  );

  static String? heightCm(String raw) => _number(
    raw,
    empty: 'Enter your height',
    min: 100,
    max: 250,
    rangeText: 'Enter a value between 100 and 250 cm',
  );

  static String? workoutMinutes(String raw) => _number(
    raw,
    empty: 'Enter a duration',
    min: 1,
    max: 1440,
    rangeText: 'Enter a value between 1 and 1,440 minutes',
    wholeNumber: true,
  );

  /// Sleep is entered as hours and minutes. Returns total minutes in [1, 1440]
  /// through [sleepMinutes], or an error message through this method.
  static String? sleep(String hours, String minutes) {
    final h = hours.trim().isEmpty ? 0 : int.tryParse(hours.trim());
    final m = minutes.trim().isEmpty ? 0 : int.tryParse(minutes.trim());
    if (h == null || m == null) return 'Enter whole numbers';
    if (h < 0 || m < 0 || m > 59) return 'Minutes must be between 0 and 59';
    final total = h * 60 + m;
    if (total < 1) return 'Enter your sleep duration';
    if (total > 1440) return 'Sleep cannot be longer than 24 hours';
    return null;
  }

  static int sleepMinutes(String hours, String minutes) =>
      (int.tryParse(hours.trim()) ?? 0) * 60 +
      (int.tryParse(minutes.trim()) ?? 0);

  /// Validator for the numeric metric types entered through the generic form.
  static String? Function(String) forType(HealthMetricType type) =>
      switch (type) {
        HealthMetricType.steps => steps,
        HealthMetricType.distance => distanceKm,
        HealthMetricType.activeMinutes => activeMinutes,
        HealthMetricType.caloriesBurned => caloriesBurned,
        HealthMetricType.bodyFat => bodyFat,
        _ => (_) => 'Unsupported metric',
      };
}
