import '../models/food.dart';
import '../models/meal.dart';
import '../models/nutrients.dart';

/// A serving a user can pick for a food: a named serving or the base unit.
class ServingOption {
  const ServingOption({
    required this.label,
    required this.baseAmount,
    this.origin,
  });

  final String label;

  /// Grams or millilitres in one of this serving.
  final double baseAmount;

  /// Null for the base unit (grams or millilitres).
  final ServingOrigin? origin;

  bool get isBaseUnit => origin == null;

  @override
  bool operator ==(Object other) =>
      other is ServingOption &&
      other.label == label &&
      other.baseAmount == baseAmount;

  @override
  int get hashCode => Object.hash(label, baseAmount);
}

/// Pure nutrition arithmetic. No storage, no widgets.
abstract final class NutrientMath {
  /// Values for [baseAmount] grams or millilitres of a food.
  static Nutrients forAmount(Nutrients per100, double baseAmount) =>
      per100.scaled(baseAmount / 100);

  /// Per-100 values from values given for one serving of [servingBaseAmount].
  static Nutrients per100FromServing(
    Nutrients perServing,
    double servingBaseAmount,
  ) => perServing.scaled(100 / servingBaseAmount);

  /// The servings offered for [food]: its own, then the base unit.
  static List<ServingOption> optionsFor(Food food) => [
    for (final s in food.servings)
      ServingOption(label: s.label, baseAmount: s.baseAmount, origin: s.origin),
    ServingOption(label: food.basis.unit, baseAmount: 1),
  ];

  /// A draft for logging [quantity] of [serving] of [food]. Copies the values
  /// at this moment, so later changes to the food do not affect the entry.
  static MealEntryDraft draftFromFood({
    required Food food,
    required ServingOption serving,
    required double quantity,
    required MealType mealType,
    required DateTime loggedAt,
  }) {
    return MealEntryDraft(
      name: food.name,
      mealType: mealType,
      loggedAt: loggedAt,
      nutrients: forAmount(food.per100, quantity * serving.baseAmount),
      foodId: food.id,
      quantity: quantity,
      servingLabel: serving.label,
      servingBaseAmount: serving.baseAmount,
      origin: food.isCustom ? EntryOrigin.custom : EntryOrigin.dataset,
      sourceName: food.datasetName,
      sourceRef: food.sourceRef,
    );
  }

  /// Rescales an entry's stored snapshot to a new portion. Returns null when
  /// the entry has no known portion to scale from.
  static Nutrients? rescale(
    MealEntry entry, {
    required double quantity,
    required double servingBaseAmount,
  }) {
    final before = entry.totalBaseAmount;
    if (before == null) return null;
    return entry.nutrients.scaled(quantity * servingBaseAmount / before);
  }

  /// "1.5", "2", "0.25". At most two decimals, no trailing zeros.
  static String formatQuantity(double q) {
    var s = q.toStringAsFixed(2);
    if (s.contains('.')) {
      s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    }
    return s;
  }

  /// "1.5 × idli" or "150 g".
  static String describePortion(double quantity, String? label) {
    final q = formatQuantity(quantity);
    if (label == null || label.isEmpty) return q;
    if (label == 'g' || label == 'ml') return '$q $label';
    return '$q × $label';
  }
}
