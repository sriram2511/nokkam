/// Totals for one local day, plus the active calorie target if one is set.
///
/// Built from stored meals. A day with no meals has `mealCount == 0`; that does
/// not mean the user ate nothing, only that nothing was logged.
class NutritionDailySummary {
  const NutritionDailySummary({
    required this.mealCount,
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.fibreG,
    this.targetCalories,
  });

  const NutritionDailySummary.empty({this.targetCalories})
    : mealCount = 0,
      calories = 0,
      proteinG = 0,
      carbsG = 0,
      fatG = 0,
      fibreG = 0;

  final int mealCount;
  final double calories;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final double fibreG;
  final double? targetCalories;

  bool get hasMeals => mealCount > 0;
  bool get hasTarget => targetCalories != null && targetCalories! > 0;

  /// Target minus consumed. Negative when over target. Null without a target.
  double? get remainingCalories =>
      hasTarget ? targetCalories! - calories : null;

  /// 0..1 for the progress indicator. Null without a target.
  double? get calorieFraction =>
      hasTarget ? (calories / targetCalories!).clamp(0.0, 1.0) : null;
}
