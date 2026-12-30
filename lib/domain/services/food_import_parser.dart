import 'dart:convert';

import '../models/food.dart';
import '../models/nutrients.dart';
import 'csv_reader.dart';
import 'nutrition_validators.dart';

/// A row that could not be imported, with the reason.
class SkippedRow {
  const SkippedRow(this.row, this.reason);

  /// 1-based position in the file (CSV line including the header, or JSON
  /// array index plus one).
  final int row;
  final String reason;
}

/// What a file contains, before anything is stored.
class FoodImportPreview {
  const FoodImportPreview({
    this.dataset,
    this.foods = const [],
    this.skipped = const [],
    this.fatalError,
  });

  const FoodImportPreview.failed(String message)
    : dataset = null,
      foods = const [],
      skipped = const [],
      fatalError = message;

  /// Dataset details found inside the file (JSON only). May be null.
  final FoodDatasetInfo? dataset;
  final List<FoodDraft> foods;
  final List<SkippedRow> skipped;

  /// Set when the file cannot be read at all.
  final String? fatalError;

  bool get hasFoods => foods.isNotEmpty;

  int get servingCount => foods.fold(0, (n, f) => n + f.servings.length);

  int get derivedServingCount => foods.fold(
    0,
    (n, f) =>
        n + f.servings.where((s) => s.origin == ServingOrigin.derived).length,
  );
}

/// Reads food data from CSV or JSON text.
///
/// Rules that keep imported data trustworthy:
///  * A blank, `NA`, `N`, `Tr`, `-` or similar cell is **unknown** (null),
///    never zero.
///  * A cell that is not a number and not one of those markers rejects the
///    row, rather than being guessed.
///  * Energy (kcal) is required. Rows outside plausible ranges are rejected.
///  * Serving sizes come from the file. The only calculation allowed is the
///    INDB layout's per-serving to per-100 ratio, and the result is flagged
///    [ServingOrigin.derived].
abstract final class FoodImportParser {
  static const _unknownMarkers = {'', 'na', 'n/a', 'n', 'tr', '-', '--', 'nd'};

  static FoodImportPreview parse(String content) {
    final trimmed = content.trimLeft().replaceFirst('\uFEFF', '');
    if (trimmed.isEmpty) {
      return const FoodImportPreview.failed('The file is empty.');
    }
    try {
      if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
        return _parseJson(trimmed);
      }
      return _parseCsv(content);
    } on FormatException catch (e) {
      return FoodImportPreview.failed('Could not read the file: ${e.message}');
    }
  }

  // ---------------------------------------------------------------- numbers

  /// Parsed number, null for an "unknown" marker, or throws [_BadNumber].
  static double? _number(Object? raw, String column) {
    if (raw == null) return null;
    if (raw is num) {
      final d = raw.toDouble();
      if (d.isNaN || d.isInfinite) throw _BadNumber(column);
      return d;
    }
    final s = raw.toString().trim();
    if (_unknownMarkers.contains(s.toLowerCase())) return null;
    final d = double.tryParse(s.replaceAll(',', '.'));
    if (d == null || d.isNaN || d.isInfinite) throw _BadNumber(column);
    return d;
  }

  static String? _text(Object? raw) {
    if (raw == null) return null;
    final s = raw.toString().trim();
    return s.isEmpty ? null : s;
  }

  // -------------------------------------------------------------- validation

  /// Checks a food and returns the reason to reject it, or null.
  static String? _validate(FoodDraft f) {
    final nameError = NutritionValidators.name(f.name);
    if (nameError != null) return nameError;
    if (f.per100.calories == null) return 'No energy (kcal) value';
    for (final k in NutrientKind.values) {
      final v = f.per100.valueOf(k);
      if (v == null) continue;
      if (v < 0 || v > NutritionValidators.per100Max(k)) {
        return '${k.label} value $v is outside the expected range';
      }
    }
    return null;
  }

  // -------------------------------------------------------------------- CSV

  static const _aliases = <String, String>{
    'name': 'name',
    'food_name': 'name',
    'food': 'name',
    'local_name': 'local_name',
    'localname': 'local_name',
    'category': 'category',
    'food_group': 'category',
    'basis': 'basis',
    'source_ref': 'source_ref',
    'sourceref': 'source_ref',
    'food_code': 'source_ref',
    'code': 'source_ref',
    'calories': 'calories',
    'calories_per_100': 'calories',
    'energy_kcal': 'calories',
    'kcal': 'calories',
    'protein': 'protein',
    'protein_per_100': 'protein',
    'protein_g': 'protein',
    'carbs': 'carbs',
    'carbs_per_100': 'carbs',
    'carb_g': 'carbs',
    'carbohydrate_g': 'carbs',
    'fat': 'fat',
    'fat_per_100': 'fat',
    'fat_g': 'fat',
    'fibre': 'fibre',
    'fibre_per_100': 'fibre',
    'fibre_g': 'fibre',
    'fiber_g': 'fibre',
    'serving_label': 'serving_label',
    'servings_unit': 'serving_label',
    'serving_amount': 'serving_amount',
    'serving_grams': 'serving_amount',
    // Per-serving columns, used only to derive a serving size.
    'unit_serving_energy_kcal': 'unit_kcal',
    'unit_serving_protein_g': 'unit_protein',
  };

  static String _normaliseHeader(String h) =>
      h.trim().toLowerCase().replaceAll(RegExp(r'[\s\-]+'), '_');

  static FoodImportPreview _parseCsv(String content) {
    final rows = CsvReader.parse(content);
    if (rows.length < 2) {
      return const FoodImportPreview.failed(
        'The file needs a header row and at least one food.',
      );
    }
    final columns = <String, int>{};
    final header = rows.first;
    for (var i = 0; i < header.length; i++) {
      final key = _aliases[_normaliseHeader(header[i])];
      if (key != null) columns.putIfAbsent(key, () => i);
    }
    if (!columns.containsKey('name') || !columns.containsKey('calories')) {
      return const FoodImportPreview.failed(
        'The header row must include a name column and a calories column '
        '(for example "name" and "calories_per_100").',
      );
    }

    String? cell(List<String> row, String key) {
      final i = columns[key];
      if (i == null || i >= row.length) return null;
      return row[i];
    }

    final foods = <FoodDraft>[];
    final skipped = <SkippedRow>[];
    final seen = <String>{};

    for (var r = 1; r < rows.length; r++) {
      final row = rows[r];
      final fileRow = r + 1;
      try {
        final per100 = Nutrients(
          calories: _number(cell(row, 'calories'), 'calories'),
          proteinG: _number(cell(row, 'protein'), 'protein'),
          carbsG: _number(cell(row, 'carbs'), 'carbs'),
          fatG: _number(cell(row, 'fat'), 'fat'),
          fibreG: _number(cell(row, 'fibre'), 'fibre'),
        );
        final basisText = _text(cell(row, 'basis'))?.toLowerCase();
        if (basisText != null && basisText != 'g' && basisText != 'ml') {
          skipped.add(SkippedRow(fileRow, 'Basis must be g or ml'));
          continue;
        }
        final draft = FoodDraft(
          name: _text(cell(row, 'name')) ?? '',
          localName: _text(cell(row, 'local_name')),
          category: _text(cell(row, 'category')),
          basis: FoodBasis.fromUnit(basisText),
          per100: per100,
          sourceRef: _text(cell(row, 'source_ref')),
          servings: _csvServing(
            label: _text(cell(row, 'serving_label')),
            explicitAmount: cell(row, 'serving_amount'),
            unitKcal: cell(row, 'unit_kcal'),
            unitProtein: cell(row, 'unit_protein'),
            per100: per100,
          ),
        );
        final problem = _validate(draft);
        if (problem != null) {
          skipped.add(SkippedRow(fileRow, problem));
          continue;
        }
        final key = draft.sourceRef ?? draft.name.toLowerCase();
        if (!seen.add(key)) {
          skipped.add(
            SkippedRow(fileRow, 'Duplicate of "$key" earlier in the file'),
          );
          continue;
        }
        foods.add(draft);
      } on _BadNumber catch (e) {
        skipped.add(SkippedRow(fileRow, 'Invalid number in ${e.column}'));
      }
    }
    return FoodImportPreview(foods: foods, skipped: skipped);
  }

  /// One serving from a CSV row: stated, or derived (INDB layout), or none.
  static List<ServingDraft> _csvServing({
    required String? label,
    required String? explicitAmount,
    required String? unitKcal,
    required String? unitProtein,
    required Nutrients per100,
  }) {
    if (label == null ||
        label.length > NutritionValidators.maxServingLabelLength) {
      return const [];
    }
    double? number(String? raw, String column) {
      try {
        return _number(raw, column);
      } on _BadNumber {
        return null;
      }
    }

    final stated = number(explicitAmount, 'serving_amount');
    if (stated != null) {
      if (stated <= 0 || stated > 5000) return const [];
      return [
        ServingDraft(
          label: label,
          baseAmount: stated,
          isDefault: true,
          origin: ServingOrigin.source,
        ),
      ];
    }

    // INDB layout: serving weight = per-serving energy / per-100 energy x 100.
    final kcal100 = per100.calories;
    final servingKcal = number(unitKcal, 'unit_serving_energy_kcal');
    if (kcal100 == null ||
        kcal100 <= 0 ||
        servingKcal == null ||
        servingKcal <= 0) {
      return const [];
    }
    final amount = servingKcal / kcal100 * 100;

    // Cross-check with protein when both are present. A mismatch means the
    // file is inconsistent, so no serving is derived.
    final p100 = per100.proteinG;
    final pServing = number(unitProtein, 'unit_serving_protein_g');
    if (p100 != null && pServing != null && p100 >= 1) {
      final byProtein = pServing / p100 * 100;
      if ((byProtein - amount).abs() / amount > 0.03) return const [];
    }
    if (amount < 1 || amount > 5000) return const [];
    return [
      ServingDraft(
        label: label,
        baseAmount: (amount * 10).roundToDouble() / 10,
        isDefault: true,
        origin: ServingOrigin.derived,
      ),
    ];
  }

  // ------------------------------------------------------------------- JSON

  static FoodImportPreview _parseJson(String content) {
    final decoded = jsonDecode(content);
    FoodDatasetInfo? dataset;
    List<dynamic> list;
    if (decoded is List) {
      list = decoded;
    } else if (decoded is Map<String, dynamic>) {
      final meta = decoded['dataset'];
      if (meta is Map<String, dynamic>) {
        final name = _text(meta['name']);
        if (name != null) {
          dataset = FoodDatasetInfo(
            name: name,
            version: _text(meta['version']),
            publisher: _text(meta['publisher']),
            licence: _text(meta['licence'] ?? meta['license']),
            url: _text(meta['url']),
          );
        }
      }
      final foods = decoded['foods'];
      if (foods is! List) {
        return const FoodImportPreview.failed('Expected a "foods" list.');
      }
      list = foods;
    } else {
      return const FoodImportPreview.failed('Unexpected JSON structure.');
    }

    final foods = <FoodDraft>[];
    final skipped = <SkippedRow>[];
    final seen = <String>{};

    for (var i = 0; i < list.length; i++) {
      final fileRow = i + 1;
      final item = list[i];
      if (item is! Map<String, dynamic>) {
        skipped.add(SkippedRow(fileRow, 'Not an object'));
        continue;
      }
      try {
        final p = item['per100'];
        final per = p is Map<String, dynamic> ? p : const <String, dynamic>{};
        final basisText = _text(item['basis'])?.toLowerCase();
        if (basisText != null && basisText != 'g' && basisText != 'ml') {
          skipped.add(SkippedRow(fileRow, 'Basis must be g or ml'));
          continue;
        }
        final servings = <ServingDraft>[];
        final rawServings = item['servings'];
        if (rawServings is List) {
          for (final s in rawServings) {
            if (s is! Map<String, dynamic>) continue;
            final label = _text(s['label']);
            double? amount;
            try {
              amount = _number(s['amount'], 'servings.amount');
            } on _BadNumber {
              amount = null;
            }
            if (label == null ||
                label.length > NutritionValidators.maxServingLabelLength ||
                amount == null ||
                amount <= 0 ||
                amount > 5000) {
              continue;
            }
            servings.add(
              ServingDraft(
                label: label,
                baseAmount: amount,
                isDefault: s['default'] == true,
                origin: ServingOrigin.fromName(
                  _text(s['origin']) ?? ServingOrigin.source.name,
                ),
              ),
            );
          }
        }
        final draft = FoodDraft(
          name: _text(item['name']) ?? '',
          localName: _text(item['localName']),
          category: _text(item['category']),
          basis: FoodBasis.fromUnit(basisText),
          per100: Nutrients(
            calories: _number(per['calories'], 'calories'),
            proteinG: _number(per['protein'], 'protein'),
            carbsG: _number(per['carbs'], 'carbs'),
            fatG: _number(per['fat'], 'fat'),
            fibreG: _number(per['fibre'], 'fibre'),
          ),
          sourceRef: _text(item['sourceRef']),
          servings: servings,
        );
        final problem = _validate(draft);
        if (problem != null) {
          skipped.add(SkippedRow(fileRow, problem));
          continue;
        }
        final key = draft.sourceRef ?? draft.name.toLowerCase();
        if (!seen.add(key)) {
          skipped.add(
            SkippedRow(fileRow, 'Duplicate of "$key" earlier in the file'),
          );
          continue;
        }
        foods.add(draft);
      } on _BadNumber catch (e) {
        skipped.add(SkippedRow(fileRow, 'Invalid number in ${e.column}'));
      }
    }
    return FoodImportPreview(dataset: dataset, foods: foods, skipped: skipped);
  }
}

class _BadNumber implements Exception {
  const _BadNumber(this.column);
  final String column;
}
