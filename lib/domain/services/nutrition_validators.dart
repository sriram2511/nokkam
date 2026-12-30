import '../models/nutrients.dart';

/// Input validation for Nutrition forms. Each method returns an error message,
/// or null when the input is valid.
abstract final class NutritionValidators {
  static const maxNameLength = 120;
  static const maxServingLabelLength = 40;

  /// Accepts a comma as the decimal separator.
  static double? parse(String raw) =>
      double.tryParse(raw.trim().replaceAll(',', '.'));

  static String? _range(
    String raw, {
    required double min,
    required double max,
    required String rangeText,
    bool minExclusive = false,
  }) {
    final v = parse(raw);
    if (v == null || v.isNaN || v.isInfinite) return 'Enter a valid number';
    if (v < min || v > max || (minExclusive && v == min)) return rangeText;
    return null;
  }

  static String? name(String raw, {String what = 'name'}) {
    final t = raw.trim();
    if (t.isEmpty) return 'Enter a $what';
    if (t.length > maxNameLength) {
      return 'Use $maxNameLength characters or fewer';
    }
    return null;
  }

  /// Number of servings, for example 1.5.
  static String? quantity(String raw) {
    if (raw.trim().isEmpty) return 'Enter a quantity';
    return _range(
      raw,
      min: 0,
      max: 10000,
      minExclusive: true,
      rangeText: 'Enter a quantity above 0 and up to 10,000',
    );
  }

  static String? servingLabel(String raw, {bool required = true}) {
    final t = raw.trim();
    if (t.isEmpty) return required ? 'Enter a serving name' : null;
    if (t.length > maxServingLabelLength) {
      return 'Use $maxServingLabelLength characters or fewer';
    }
    return null;
  }

  /// Grams or millilitres in one serving.
  static String? servingAmount(String raw) {
    if (raw.trim().isEmpty) return 'Enter the serving size';
    return _range(
      raw,
      min: 0,
      max: 5000,
      minExclusive: true,
      rangeText: 'Enter a size above 0 and up to 5,000',
    );
  }

  /// Largest value accepted for one entry, per nutrient.
  static double entryMax(NutrientKind kind) =>
      kind == NutrientKind.calories ? 20000 : 2000;

  /// Largest value accepted per 100 g or 100 ml of a food.
  static double per100Max(NutrientKind kind) =>
      kind == NutrientKind.calories ? 1000 : 100;

  /// Largest daily target accepted.
  static double targetMax(NutrientKind kind) => switch (kind) {
    NutrientKind.calories => 20000,
    NutrientKind.fibre => 500,
    _ => 2000,
  };

  /// Optional nutrient for one entry. Blank is allowed and means unknown.
  static String? entryNutrient(String raw, NutrientKind kind) =>
      _optional(raw, entryMax(kind), kind);

  /// Per-100 (or per-serving) value of a food. Blank means unknown.
  static String? foodNutrient(
    String raw,
    NutrientKind kind, {
    bool requiredValue = false,
    bool perServing = false,
  }) {
    if (raw.trim().isEmpty) {
      return requiredValue ? 'Enter ${kind.label.toLowerCase()}' : null;
    }
    return _optional(raw, perServing ? entryMax(kind) : per100Max(kind), kind);
  }

  /// Daily target. Blank clears the target.
  static String? target(String raw, NutrientKind kind) =>
      _optional(raw, targetMax(kind), kind, minExclusive: true);

  static String? _optional(
    String raw,
    double max,
    NutrientKind kind, {
    bool minExclusive = false,
  }) {
    if (raw.trim().isEmpty) return null;
    final text = max >= 1000
        ? 'Enter a value between 0 and ${_thousands(max)} ${kind.unit}'
        : 'Enter a value between 0 and ${max.round()} ${kind.unit}';
    return _range(
      raw,
      min: 0,
      max: max,
      minExclusive: minExclusive,
      rangeText: minExclusive
          ? 'Enter a value above 0 and up to ${_thousands(max)} ${kind.unit}'
          : text,
    );
  }

  static String _thousands(double v) {
    final s = v.round().toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }

  /// Parses an optional field. Null for blank input.
  static double? parseOptional(String raw) =>
      raw.trim().isEmpty ? null : parse(raw);
}
