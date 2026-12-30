import '../../core/utils/date_utils.dart';
import 'nutrients.dart';

enum MealType {
  breakfast('Breakfast'),
  lunch('Lunch'),
  dinner('Dinner'),
  snack('Snacks'),

  /// Rows saved before the Nutrition module had meal types.
  other('Other');

  const MealType(this.label);
  final String label;

  /// The four types a user can log into.
  static const loggable = [breakfast, lunch, dinner, snack];

  static MealType fromName(String? name) => MealType.values.firstWhere(
    (t) => t.name == name,
    orElse: () => MealType.other,
  );

  /// A sensible default for the time of day.
  static MealType forTime(DateTime now) {
    final h = now.hour;
    if (h >= 4 && h < 11) return breakfast;
    if (h >= 11 && h < 16) return lunch;
    if (h >= 16 && h < 18) return snack;
    if (h >= 18 && h < 23) return dinner;
    return snack;
  }
}

/// Where an entry's values came from.
enum EntryOrigin {
  /// Typed in for this entry only.
  manual,

  /// From a food the user created.
  custom,

  /// From an imported dataset.
  dataset;

  static EntryOrigin fromName(String? name) => EntryOrigin.values.firstWhere(
    (o) => o.name == name,
    orElse: () => EntryOrigin.manual,
  );
}

/// A logged meal entry. [nutrients] is a snapshot: later edits to the food or
/// dataset never change it.
class MealEntry {
  const MealEntry({
    required this.id,
    required this.name,
    required this.mealType,
    required this.loggedAt,
    this.nutrients = Nutrients.unknown,
    this.foodId,
    this.quantity,
    this.servingLabel,
    this.servingBaseAmount,
    this.origin = EntryOrigin.manual,
    this.sourceName,
    this.sourceRef,
  });

  final int id;
  final String name;
  final MealType mealType;
  final DateTime loggedAt;
  final Nutrients nutrients;

  /// The food this was taken from. Null for manual entries and after the food
  /// is deleted.
  final int? foodId;

  /// Number of servings, for example 1.5.
  final double? quantity;
  final String? servingLabel;

  /// Grams or millilitres in one serving, when known.
  final double? servingBaseAmount;
  final EntryOrigin origin;

  /// Dataset name at the time of logging.
  final String? sourceName;
  final String? sourceRef;

  DateTime get day => dateOnly(loggedAt);

  /// Total grams or millilitres, when the serving size is known.
  double? get totalBaseAmount {
    final q = quantity;
    final s = servingBaseAmount;
    if (q == null || s == null || q <= 0 || s <= 0) return null;
    return q * s;
  }

  /// "Custom", the dataset name, or null for manual entries.
  String? get sourceLabel => switch (origin) {
    EntryOrigin.manual => null,
    EntryOrigin.custom => 'Custom',
    EntryOrigin.dataset => sourceName ?? 'Dataset',
  };
}

/// Input for adding or replacing an entry.
class MealEntryDraft {
  const MealEntryDraft({
    required this.name,
    required this.mealType,
    required this.loggedAt,
    this.nutrients = Nutrients.unknown,
    this.foodId,
    this.quantity,
    this.servingLabel,
    this.servingBaseAmount,
    this.origin = EntryOrigin.manual,
    this.sourceName,
    this.sourceRef,
  });

  final String name;
  final MealType mealType;
  final DateTime loggedAt;
  final Nutrients nutrients;
  final int? foodId;
  final double? quantity;
  final String? servingLabel;
  final double? servingBaseAmount;
  final EntryOrigin origin;
  final String? sourceName;
  final String? sourceRef;
}

/// Targets in effect on a day. A null value means no target for that nutrient.
class NutritionTargetValues {
  const NutritionTargetValues({
    this.calories,
    this.proteinG,
    this.carbsG,
    this.fatG,
    this.fibreG,
  });

  static const none = NutritionTargetValues();

  final double? calories;
  final double? proteinG;
  final double? carbsG;
  final double? fatG;
  final double? fibreG;

  double? valueOf(NutrientKind kind) => switch (kind) {
    NutrientKind.calories => calories,
    NutrientKind.protein => proteinG,
    NutrientKind.carbs => carbsG,
    NutrientKind.fat => fatG,
    NutrientKind.fibre => fibreG,
  };

  bool get hasAny => NutrientKind.values.any((k) => valueOf(k) != null);

  @override
  bool operator ==(Object other) =>
      other is NutritionTargetValues &&
      other.calories == calories &&
      other.proteinG == proteinG &&
      other.carbsG == carbsG &&
      other.fatG == fatG &&
      other.fibreG == fibreG;

  @override
  int get hashCode => Object.hash(calories, proteinG, carbsG, fatG, fibreG);
}

/// Entries and totals for one day.
class DayNutrition {
  DayNutrition({
    required this.day,
    required this.entries,
    this.targets = NutritionTargetValues.none,
  }) : totals = NutrientTotals.of(entries.map((e) => e.nutrients));

  final DateTime day;
  final List<MealEntry> entries;
  final NutritionTargetValues targets;
  final NutrientTotals totals;

  List<MealEntry> entriesFor(MealType type) => [
    for (final e in entries)
      if (e.mealType == type) e,
  ];

  /// Target minus consumed calories. Null without a calorie target.
  double? get remainingCalories {
    final t = targets.calories;
    return t == null || t <= 0
        ? null
        : t - totals.valueOf(NutrientKind.calories);
  }

  /// Consumed over target, 0..1. Null without a target for [kind].
  double? fractionOf(NutrientKind kind) {
    final t = targets.valueOf(kind);
    if (t == null || t <= 0) return null;
    return (totals.valueOf(kind) / t).clamp(0.0, 1.0);
  }
}

/// One day in the history list.
class DayTotals {
  DayTotals({required this.day, required this.entries})
    : totals = NutrientTotals.of(entries.map((e) => e.nutrients));

  final DateTime day;
  final List<MealEntry> entries;
  final NutrientTotals totals;
}
