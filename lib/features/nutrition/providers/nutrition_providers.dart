import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/date_utils.dart';
import '../../../data/providers.dart';
import '../../../domain/models/food.dart';
import '../../../domain/models/meal.dart';
import '../../../domain/services/bundled_food_service.dart';

/// How many days the History tab looks back.
const nutritionHistoryDays = 90;

/// The day shown on the Nutrition page. Resets to today when the page closes.
class SelectedNutritionDay extends Notifier<DateTime> {
  @override
  DateTime build() => dateOnly(ref.read(clockProvider)());

  void select(DateTime day) => state = dateOnly(day);
}

final selectedNutritionDayProvider =
    NotifierProvider.autoDispose<SelectedNutritionDay, DateTime>(
      SelectedNutritionDay.new,
    );

final dayEntriesProvider = StreamProvider.autoDispose<List<MealEntry>>((ref) {
  final day = ref.watch(selectedNutritionDayProvider);
  return ref
      .watch(nutritionRepositoryProvider)
      .watchEntries(from: day, to: day);
});

final dayTargetsProvider = StreamProvider.autoDispose<NutritionTargetValues>((
  ref,
) {
  final day = ref.watch(selectedNutritionDayProvider);
  return ref.watch(nutritionRepositoryProvider).watchTargets(day);
});

/// Entries and targets for the selected day, as one value.
final dayNutritionProvider = Provider.autoDispose<AsyncValue<DayNutrition>>((
  ref,
) {
  final day = ref.watch(selectedNutritionDayProvider);
  final targets = ref.watch(dayTargetsProvider).value;
  return ref
      .watch(dayEntriesProvider)
      .whenData(
        (entries) => DayNutrition(
          day: day,
          entries: entries,
          targets: targets ?? NutritionTargetValues.none,
        ),
      );
});

/// Days with at least one entry, newest first.
final nutritionHistoryProvider = StreamProvider.autoDispose<List<DayTotals>>((
  ref,
) {
  final today = dateOnly(ref.watch(clockProvider)());
  final from = DateTime(
    today.year,
    today.month,
    today.day - nutritionHistoryDays + 1,
  );
  return ref
      .watch(nutritionRepositoryProvider)
      .watchEntries(from: from, to: today)
      .map((entries) {
        final byDay = <DateTime, List<MealEntry>>{};
        for (final e in entries) {
          byDay.putIfAbsent(e.day, () => []).add(e);
        }
        final days = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
        return [for (final d in days) DayTotals(day: d, entries: byDay[d]!)];
      });
});

/// What the food search page asks for. [text] may be empty when a category or
/// diet filter is set.
typedef FoodSearchQuery = ({String text, String? category, FoodDiet? diet});

final foodSearchProvider = StreamProvider.autoDispose
    .family<List<Food>, FoodSearchQuery>(
      (ref, q) => ref
          .watch(foodRepositoryProvider)
          .watchSearch(q.text, category: q.category, diet: q.diet),
    );

final foodCategoriesProvider = StreamProvider.autoDispose<List<String>>(
  (ref) => ref.watch(foodRepositoryProvider).watchCategories(),
);

/// Loads the bundled food dataset once per app session. Watching it is what
/// triggers the first load, so search has data when the user types.
final bundledFoodStatusProvider = FutureProvider<BundledFoodStatus>(
  (ref) => ref.watch(bundledFoodServiceProvider).ensureLoaded(),
);

final recentFoodsProvider = StreamProvider.autoDispose<List<Food>>(
  (ref) => ref.watch(foodRepositoryProvider).watchRecent(),
);

final customFoodsProvider = StreamProvider.autoDispose<List<Food>>(
  (ref) => ref.watch(foodRepositoryProvider).watchCustomFoods(),
);

final foodDatasetsProvider = StreamProvider.autoDispose<List<FoodDataset>>(
  (ref) => ref.watch(foodRepositoryProvider).watchDatasets(),
);
