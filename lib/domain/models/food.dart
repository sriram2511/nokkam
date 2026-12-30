import 'nutrients.dart';

/// Diet label from a food dataset. [storedValue] is the text the dataset file
/// and the database use.
enum FoodDiet {
  vegetarian('vegetarian', 'Vegetarian'),
  egg('egg', 'Egg'),
  nonVegetarian('non_vegetarian', 'Non-vegetarian');

  const FoodDiet(this.storedValue, this.label);

  final String storedValue;
  final String label;

  static FoodDiet? fromStored(String? value) {
    for (final d in values) {
      if (d.storedValue == value) return d;
    }
    return null;
  }
}

/// What a food's per-100 values and serving sizes are measured in.
enum FoodBasis {
  gram('g'),
  millilitre('ml');

  const FoodBasis(this.unit);

  /// Stored in the database and shown in the UI.
  final String unit;

  static FoodBasis fromUnit(String? unit) => FoodBasis.values.firstWhere(
    (b) => b.unit == unit,
    orElse: () => FoodBasis.gram,
  );
}

/// How a serving size was obtained.
enum ServingOrigin {
  /// Stated by the dataset.
  source,

  /// Computed from other values in the dataset (for example per-serving
  /// energy divided by per-100 energy). Never guessed.
  derived,

  /// Entered by the user.
  user;

  static ServingOrigin fromName(String? name) => ServingOrigin.values
      .firstWhere((o) => o.name == name, orElse: () => ServingOrigin.user);
}

/// One named serving of a food. [label] names a single unit ("idli",
/// "katori"), so "1.5 idli" is quantity 1.5 of this serving.
class FoodServing {
  const FoodServing({
    required this.id,
    required this.label,
    required this.baseAmount,
    this.isDefault = false,
    this.origin = ServingOrigin.user,
  });

  final int id;
  final String label;

  /// Grams or millilitres in one serving, per the food's [FoodBasis].
  final double baseAmount;
  final bool isDefault;
  final ServingOrigin origin;
}

class Food {
  const Food({
    required this.id,
    required this.name,
    this.localName,
    this.category,
    this.basis = FoodBasis.gram,
    this.per100 = Nutrients.unknown,
    this.datasetId,
    this.datasetName,
    this.sourceRef,
    this.servings = const [],
    this.diet,
  });

  final int id;
  final String name;
  final String? localName;
  final String? category;
  final FoodBasis basis;

  /// Nutrients per 100 g (or 100 ml). Unknown values are null.
  final Nutrients per100;

  /// Null for foods the user entered.
  final int? datasetId;
  final String? datasetName;

  /// The food's code or id inside its dataset.
  final String? sourceRef;
  final List<FoodServing> servings;

  /// Null for custom foods and for datasets that do not state a diet.
  final FoodDiet? diet;

  bool get isCustom => datasetId == null;

  /// "Custom" or the dataset name.
  String get sourceLabel => datasetName ?? 'Custom';

  FoodServing? get defaultServing {
    if (servings.isEmpty) return null;
    return servings.firstWhere(
      (s) => s.isDefault,
      orElse: () => servings.first,
    );
  }
}

/// A serving to store with a food.
class ServingDraft {
  const ServingDraft({
    required this.label,
    required this.baseAmount,
    this.isDefault = false,
    this.origin = ServingOrigin.user,
  });

  final String label;
  final double baseAmount;
  final bool isDefault;
  final ServingOrigin origin;
}

/// Input for creating or updating a food, whether typed in or imported.
class FoodDraft {
  const FoodDraft({
    required this.name,
    this.localName,
    this.category,
    this.basis = FoodBasis.gram,
    required this.per100,
    this.sourceRef,
    this.servings = const [],
    this.diet,
  });

  final String name;
  final String? localName;
  final String? category;
  final FoodBasis basis;
  final Nutrients per100;

  /// Code of the food inside its dataset. Null for custom foods.
  final String? sourceRef;
  final List<ServingDraft> servings;
  final FoodDiet? diet;
}

/// Where a set of imported foods came from. Shown next to every imported food.
class FoodDatasetInfo {
  const FoodDatasetInfo({
    required this.name,
    this.version,
    this.publisher,
    this.licence,
    this.url,
  });

  final String name;
  final String? version;
  final String? publisher;
  final String? licence;
  final String? url;
}

class FoodDataset {
  const FoodDataset({
    required this.id,
    required this.info,
    required this.importedAt,
    required this.foodCount,
  });

  final int id;
  final FoodDatasetInfo info;
  final DateTime importedAt;
  final int foodCount;

  String get name => info.name;
}

/// Result of an import.
class FoodImportOutcome {
  const FoodImportOutcome({
    required this.datasetId,
    required this.added,
    required this.updated,
  });

  final int datasetId;
  final int added;
  final int updated;
}
