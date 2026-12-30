import 'dart:convert';

import '../models/food.dart';
import '../models/nutrients.dart';

/// The foods read from the bundled file, ready to store.
class BundledFoodDataset {
  const BundledFoodDataset({
    required this.info,
    required this.foods,
    required this.skipped,
  });

  final FoodDatasetInfo info;
  final List<FoodDraft> foods;

  /// Records that were not usable, for example with no energy value.
  final int skipped;
}

/// Reads `nokkam_south_indian_foods_v1.json`. Its numbers are model-generated
/// estimates, not laboratory measurements, and the dataset says so. The
/// licence field stores that statement so it appears with every food.
abstract final class SouthIndianFoodDataset {
  /// Stable name. The database finds the dataset by this name, so the
  /// dataset keeps one identity when its version changes.
  static const datasetName = 'NOKKAM South Indian Food Catalogue';

  static const estimateNotice =
      'Estimates. Model-generated values, not laboratory-verified.';

  /// Throws [FormatException] when the file is not the expected JSON shape.
  static BundledFoodDataset parse(String content) {
    final decoded = jsonDecode(content);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Expected a JSON object.');
    }
    final version = _text(decoded['version']);
    final records = decoded['foods'];
    if (version == null || records is! List) {
      throw const FormatException('Missing version or foods list.');
    }

    final foods = <FoodDraft>[];
    var skipped = 0;
    for (final record in records) {
      final draft = record is Map<String, dynamic> ? _food(record) : null;
      if (draft == null) {
        skipped++;
      } else {
        foods.add(draft);
      }
    }

    return BundledFoodDataset(
      info: FoodDatasetInfo(
        name: datasetName,
        version: version,
        publisher: 'NOKKAM',
        licence: estimateNotice,
      ),
      foods: foods,
      skipped: skipped,
    );
  }

  static FoodDraft? _food(Map<String, dynamic> r) {
    final id = _text(r['id']);
    final name = _text(r['name']);
    final per = r['nutrients_per_100g'];
    if (id == null || name == null || per is! Map<String, dynamic>) {
      return null;
    }
    final kcal = _number(per['energy_kcal']);
    // Energy is required. A food without it would show zero calories, which
    // is wrong, so the record is skipped instead.
    if (kcal == null || kcal < 0) return null;
    if (r['nutrition_basis'] != 'per_100g') return null;

    return FoodDraft(
      name: name,
      localName: _text(r['name_local']),
      category: _text(r['category']),
      basis: FoodBasis.gram,
      per100: Nutrients(
        calories: kcal,
        proteinG: _number(per['protein_g']),
        carbsG: _number(per['carbohydrate_g']),
        fatG: _number(per['total_fat_g']),
        fibreG: _number(per['dietary_fibre_g']),
      ),
      sourceRef: id,
      diet: FoodDiet.fromStored(_text(r['diet_type'])),
      servings: _serving(r['serving']),
    );
  }

  /// The dataset's typical serving, when it is stated in grams.
  static List<ServingDraft> _serving(Object? raw) {
    if (raw is! Map<String, dynamic>) return const [];
    final label = _text(raw['label']);
    final quantity = _number(raw['quantity']);
    if (label == null || quantity == null || quantity <= 0) return const [];
    if (raw['unit'] != 'g') return const [];
    return [
      ServingDraft(
        label: label,
        baseAmount: quantity,
        isDefault: true,
        origin: ServingOrigin.source,
      ),
    ];
  }

  static String? _text(Object? v) {
    if (v is! String) return null;
    final t = v.trim();
    return t.isEmpty ? null : t;
  }

  static double? _number(Object? v) {
    if (v is num && v.isFinite) return v.toDouble();
    return null;
  }
}
