import 'package:drift/drift.dart';

import '../../core/utils/date_utils.dart';
import '../../domain/models/food.dart';
import '../../domain/models/meal.dart';
import '../../domain/models/nutrients.dart';
import '../../domain/models/nutrition.dart';
import '../../domain/repositories/repositories.dart';
import '../database/app_database.dart';

String? _blankToNull(String? s) {
  final t = s?.trim();
  return t == null || t.isEmpty ? null : t;
}

/// Escapes %, _ and \ so user text is matched literally by LIKE.
String _escapeLike(String s) =>
    s.replaceAllMapped(RegExp(r'[\\%_]'), (m) => '\\${m[0]}');

class DriftNutritionRepository implements NutritionRepository {
  DriftNutritionRepository(this._db);
  final AppDatabase _db;

  @override
  Stream<NutritionDailySummary> watchDailySummary(DateTime day) {
    final start = dateOnly(day);
    final end = DateTime(start.year, start.month, start.day + 1);

    // One query watching both tables, so the summary updates when either a
    // meal or the target changes.
    return _db
        .customSelect(
          'SELECT '
          'COUNT(*) AS meal_count, '
          'COALESCE(SUM(calories), 0) AS calories, '
          'COALESCE(SUM(protein_g), 0) AS protein_g, '
          'COALESCE(SUM(carbs_g), 0) AS carbs_g, '
          'COALESCE(SUM(fat_g), 0) AS fat_g, '
          'COALESCE(SUM(fibre_g), 0) AS fibre_g, '
          '(SELECT calories FROM nutrition_targets '
          'WHERE effective_from <= ? '
          'ORDER BY effective_from DESC, id DESC LIMIT 1) AS target_calories '
          'FROM meals WHERE logged_at >= ? AND logged_at < ?',
          variables: [
            Variable.withString(dayKey(day)),
            Variable.withDateTime(start),
            Variable.withDateTime(end),
          ],
          readsFrom: {_db.meals, _db.nutritionTargets},
        )
        .watchSingle()
        .map(
          (row) => NutritionDailySummary(
            mealCount: row.read<int>('meal_count'),
            calories: row.read<double>('calories'),
            proteinG: row.read<double>('protein_g'),
            carbsG: row.read<double>('carbs_g'),
            fatG: row.read<double>('fat_g'),
            fibreG: row.read<double>('fibre_g'),
            targetCalories: row.readNullable<double>('target_calories'),
          ),
        );
  }

  MealEntry _toEntry(MealRow r) => MealEntry(
    id: r.id,
    name: r.name,
    mealType: MealType.fromName(r.mealType),
    loggedAt: r.loggedAt,
    nutrients: Nutrients(
      calories: r.calories,
      proteinG: r.proteinG,
      carbsG: r.carbsG,
      fatG: r.fatG,
      fibreG: r.fibreG,
    ),
    foodId: r.foodId,
    quantity: r.quantity,
    servingLabel: r.servingLabel,
    servingBaseAmount: r.servingBaseAmount,
    origin: EntryOrigin.fromName(r.origin),
    sourceName: r.sourceName,
    sourceRef: r.sourceRef,
  );

  MealsCompanion _companion(MealEntryDraft d) => MealsCompanion(
    name: Value(d.name.trim()),
    mealType: Value(d.mealType.name),
    loggedAt: Value(d.loggedAt),
    calories: Value(d.nutrients.calories),
    proteinG: Value(d.nutrients.proteinG),
    carbsG: Value(d.nutrients.carbsG),
    fatG: Value(d.nutrients.fatG),
    fibreG: Value(d.nutrients.fibreG),
    foodId: Value(d.foodId),
    quantity: Value(d.quantity),
    servingLabel: Value(_blankToNull(d.servingLabel)),
    servingBaseAmount: Value(d.servingBaseAmount),
    origin: Value(d.origin.name),
    sourceName: Value(_blankToNull(d.sourceName)),
    sourceRef: Value(_blankToNull(d.sourceRef)),
  );

  @override
  Stream<List<MealEntry>> watchEntries({
    required DateTime from,
    required DateTime to,
  }) {
    final start = dateOnly(from);
    final end = DateTime(to.year, to.month, to.day + 1);
    final query = _db.select(_db.meals)
      ..where(
        (m) =>
            m.loggedAt.isBiggerOrEqualValue(start) &
            m.loggedAt.isSmallerThanValue(end),
      )
      ..orderBy([
        (m) => OrderingTerm.asc(m.loggedAt),
        (m) => OrderingTerm.asc(m.id),
      ]);
    return query.watch().map((rows) => rows.map(_toEntry).toList());
  }

  @override
  Future<int> addEntry(MealEntryDraft draft) =>
      _db.into(_db.meals).insert(_companion(draft));

  @override
  Future<void> updateEntry(int id, MealEntryDraft draft) async {
    await (_db.update(
      _db.meals,
    )..where((m) => m.id.equals(id))).write(_companion(draft));
  }

  @override
  Future<void> deleteEntry(int id) async {
    await (_db.delete(_db.meals)..where((m) => m.id.equals(id))).go();
  }

  @override
  Stream<NutritionTargetValues> watchTargets(DateTime day) {
    final key = dayKey(day);
    final query = _db.select(_db.nutritionTargets)
      ..where((t) => t.effectiveFrom.isSmallerOrEqualValue(key))
      ..orderBy([
        (t) => OrderingTerm.desc(t.effectiveFrom),
        (t) => OrderingTerm.desc(t.id),
      ])
      ..limit(1);
    return query.watchSingleOrNull().map(
      (r) => r == null
          ? NutritionTargetValues.none
          : NutritionTargetValues(
              calories: r.calories,
              proteinG: r.proteinG,
              carbsG: r.carbsG,
              fatG: r.fatG,
              fibreG: r.fibreG,
            ),
    );
  }

  @override
  Future<void> saveTargets(
    NutritionTargetValues targets, {
    required DateTime effectiveFrom,
  }) async {
    final key = dayKey(effectiveFrom);
    await _db.transaction(() async {
      final companion = NutritionTargetsCompanion(
        effectiveFrom: Value(key),
        calories: Value(targets.calories),
        proteinG: Value(targets.proteinG),
        carbsG: Value(targets.carbsG),
        fatG: Value(targets.fatG),
        fibreG: Value(targets.fibreG),
      );
      final existing =
          await (_db.select(_db.nutritionTargets)
                ..where((t) => t.effectiveFrom.equals(key))
                ..limit(1))
              .getSingleOrNull();
      if (existing == null) {
        await _db.into(_db.nutritionTargets).insert(companion);
      } else {
        await (_db.update(
          _db.nutritionTargets,
        )..where((t) => t.id.equals(existing.id))).write(companion);
      }
    });
  }
}

class DriftFoodRepository implements FoodRepository {
  DriftFoodRepository(this._db);
  final AppDatabase _db;

  // ---------------------------------------------------------------- reading

  Future<List<Food>> _hydrate(List<FoodRow> rows) async {
    if (rows.isEmpty) return const [];
    final ids = [for (final r in rows) r.id];
    final servingRows =
        await (_db.select(_db.foodServings)
              ..where((s) => s.foodId.isIn(ids))
              ..orderBy([
                (s) => OrderingTerm.desc(s.isDefault),
                (s) => OrderingTerm.asc(s.id),
              ]))
            .get();
    final byFood = <int, List<FoodServing>>{};
    for (final s in servingRows) {
      byFood
          .putIfAbsent(s.foodId, () => [])
          .add(
            FoodServing(
              id: s.id,
              label: s.label,
              baseAmount: s.baseAmount,
              isDefault: s.isDefault,
              origin: ServingOrigin.fromName(s.origin),
            ),
          );
    }
    final datasetIds = {
      for (final r in rows)
        if (r.datasetId != null) r.datasetId!,
    };
    final names = <int, String>{};
    if (datasetIds.isNotEmpty) {
      final ds = await (_db.select(
        _db.foodDatasets,
      )..where((d) => d.id.isIn(datasetIds))).get();
      for (final d in ds) {
        names[d.id] = d.name;
      }
    }
    return [
      for (final r in rows)
        Food(
          id: r.id,
          name: r.name,
          localName: r.localName,
          category: r.category,
          basis: FoodBasis.fromUnit(r.basis),
          per100: Nutrients(
            calories: r.caloriesPer100,
            proteinG: r.proteinPer100,
            carbsG: r.carbsPer100,
            fatG: r.fatPer100,
            fibreG: r.fibrePer100,
          ),
          datasetId: r.datasetId,
          datasetName: r.datasetId == null ? null : names[r.datasetId],
          sourceRef: r.sourceRef,
          servings: byFood[r.id] ?? const [],
          diet: FoodDiet.fromStored(r.dietType),
        ),
    ];
  }

  @override
  Stream<List<Food>> watchSearch(
    String query, {
    int limit = 50,
    String? category,
    FoodDiet? diet,
  }) {
    final words = query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty && category == null && diet == null) {
      return Stream.value(const []);
    }

    final select = _db.select(_db.foods)
      ..where((f) {
        Expression<bool> all = const Constant(true);
        for (final w in words) {
          final pattern = '%${_escapeLike(w)}%';
          all =
              all &
              (f.name.like(pattern, escapeChar: r'\') |
                  f.localName.like(pattern, escapeChar: r'\') |
                  f.category.like(pattern, escapeChar: r'\'));
        }
        if (category != null) all = all & f.category.equals(category);
        if (diet != null) all = all & f.dietType.equals(diet.storedValue);
        return all;
      })
      ..limit(300);

    int rank(FoodRow r) {
      if (words.isEmpty) return 0;
      final name = r.name.toLowerCase();
      if (name == words.join(' ')) return 0;
      if (name.startsWith(words.first)) return 1;
      if (name
          .split(RegExp(r'[\s,()/-]+'))
          .any((t) => t.startsWith(words.first))) {
        return 2;
      }
      return 3;
    }

    return select.watch().asyncMap((rows) {
      final sorted = [...rows]
        ..sort((a, b) {
          final byRank = rank(a).compareTo(rank(b));
          if (byRank != 0) return byRank;
          final byLength = a.name.length.compareTo(b.name.length);
          return byLength != 0 ? byLength : a.name.compareTo(b.name);
        });
      return _hydrate(sorted.take(limit).toList());
    });
  }

  @override
  Stream<List<Food>> watchRecent({int limit = 10}) {
    return _db
        .customSelect(
          'SELECT food_id FROM meals WHERE food_id IS NOT NULL '
          'GROUP BY food_id ORDER BY MAX(logged_at) DESC, MAX(id) DESC '
          'LIMIT ?',
          variables: [Variable.withInt(limit)],
          readsFrom: {_db.meals, _db.foods, _db.foodServings},
        )
        .watch()
        .asyncMap((rows) async {
          final ids = [for (final r in rows) r.read<int>('food_id')];
          if (ids.isEmpty) return const <Food>[];
          final foodRows = await (_db.select(
            _db.foods,
          )..where((f) => f.id.isIn(ids))).get();
          final foods = await _hydrate(foodRows);
          final byId = {for (final f in foods) f.id: f};
          return [
            for (final id in ids)
              if (byId[id] != null) byId[id]!,
          ];
        });
  }

  @override
  Future<Food?> getFood(int id) async {
    final row = await (_db.select(
      _db.foods,
    )..where((f) => f.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    return (await _hydrate([row])).single;
  }

  @override
  Stream<List<Food>> watchCustomFoods() {
    final query = _db.select(_db.foods)
      ..where((f) => f.datasetId.isNull())
      ..orderBy([(f) => OrderingTerm.asc(f.name.lower())]);
    return query.watch().asyncMap(_hydrate);
  }

  @override
  Stream<List<FoodDataset>> watchDatasets() {
    final count = _db.foods.id.count();
    final query =
        _db.select(_db.foodDatasets).join([
            leftOuterJoin(
              _db.foods,
              _db.foods.datasetId.equalsExp(_db.foodDatasets.id),
            ),
          ])
          ..addColumns([count])
          ..groupBy([_db.foodDatasets.id])
          ..orderBy([
            OrderingTerm.desc(_db.foodDatasets.importedAt),
            OrderingTerm.desc(_db.foodDatasets.id),
          ]);
    return query.watch().map(
      (rows) => [
        for (final r in rows)
          () {
            final d = r.readTable(_db.foodDatasets);
            return FoodDataset(
              id: d.id,
              info: FoodDatasetInfo(
                name: d.name,
                version: d.version,
                publisher: d.publisher,
                licence: d.licence,
                url: d.url,
              ),
              importedAt: d.importedAt,
              foodCount: r.read(count) ?? 0,
            );
          }(),
      ],
    );
  }

  // ---------------------------------------------------------------- writing

  FoodsCompanion _foodCompanion(FoodDraft d, {int? datasetId}) =>
      FoodsCompanion(
        name: Value(d.name.trim()),
        localName: Value(_blankToNull(d.localName)),
        category: Value(_blankToNull(d.category)),
        basis: Value(d.basis.unit),
        caloriesPer100: Value(d.per100.calories),
        proteinPer100: Value(d.per100.proteinG),
        carbsPer100: Value(d.per100.carbsG),
        fatPer100: Value(d.per100.fatG),
        fibrePer100: Value(d.per100.fibreG),
        datasetId: Value(datasetId),
        sourceRef: Value(_blankToNull(d.sourceRef)),
        dietType: Value(d.diet?.storedValue),
        updatedAt: Value(DateTime.now()),
      );

  /// Servings with unique labels and exactly one default.
  List<ServingDraft> _cleanServings(List<ServingDraft> servings) {
    final seen = <String>{};
    final out = <ServingDraft>[];
    for (final s in servings) {
      final label = s.label.trim();
      if (label.isEmpty || s.baseAmount <= 0) continue;
      if (!seen.add(label.toLowerCase())) continue;
      out.add(
        ServingDraft(
          label: label,
          baseAmount: s.baseAmount,
          isDefault: s.isDefault,
          origin: s.origin,
        ),
      );
    }
    final defaultIndex = out.indexWhere((s) => s.isDefault);
    return [
      for (var i = 0; i < out.length; i++)
        ServingDraft(
          label: out[i].label,
          baseAmount: out[i].baseAmount,
          isDefault: i == (defaultIndex < 0 ? 0 : defaultIndex),
          origin: out[i].origin,
        ),
    ];
  }

  Future<void> _replaceServings(int foodId, List<ServingDraft> servings) async {
    await (_db.delete(
      _db.foodServings,
    )..where((s) => s.foodId.equals(foodId))).go();
    final clean = _cleanServings(servings);
    if (clean.isEmpty) return;
    await _db.batch((b) {
      b.insertAll(_db.foodServings, [
        for (final s in clean)
          FoodServingsCompanion.insert(
            foodId: foodId,
            label: s.label,
            baseAmount: s.baseAmount,
            isDefault: Value(s.isDefault),
            origin: Value(s.origin.name),
          ),
      ]);
    });
  }

  @override
  Future<int> addCustomFood(FoodDraft draft) {
    return _db.transaction(() async {
      final id = await _db
          .into(_db.foods)
          .insert(_foodCompanion(draft).copyWith(sourceRef: const Value(null)));
      await _replaceServings(id, draft.servings);
      return id;
    });
  }

  @override
  Future<void> updateCustomFood(int id, FoodDraft draft) {
    return _db.transaction(() async {
      final updated =
          await (_db.update(
            _db.foods,
          )..where((f) => f.id.equals(id) & f.datasetId.isNull())).write(
            _foodCompanion(draft).copyWith(sourceRef: const Value(null)),
          );
      if (updated == 0) return;
      await _replaceServings(id, draft.servings);
    });
  }

  @override
  Future<void> deleteFood(int id) async {
    await (_db.delete(_db.foods)..where((f) => f.id.equals(id))).go();
  }

  @override
  Future<FoodImportOutcome> importDataset(
    FoodDatasetInfo info,
    List<FoodDraft> foods,
  ) {
    return _db.transaction(() async {
      final name = info.name.trim();
      final version = _blankToNull(info.version);

      // The same dataset name and version is updated, not duplicated.
      final existing =
          await (_db.select(_db.foodDatasets)..where(
                (d) =>
                    d.name.lower().equals(name.toLowerCase()) &
                    (version == null
                        ? d.version.isNull()
                        : d.version.equals(version)),
              ))
              .getSingleOrNull();

      final companion = FoodDatasetsCompanion(
        name: Value(name),
        version: Value(version),
        publisher: Value(_blankToNull(info.publisher)),
        licence: Value(_blankToNull(info.licence)),
        url: Value(_blankToNull(info.url)),
        importedAt: Value(DateTime.now()),
      );
      final int datasetId;
      if (existing == null) {
        datasetId = await _db.into(_db.foodDatasets).insert(companion);
      } else {
        datasetId = existing.id;
        await (_db.update(
          _db.foodDatasets,
        )..where((d) => d.id.equals(datasetId))).write(companion);
      }

      return _upsertDatasetFoods(datasetId, foods);
    });
  }

  /// Adds or updates the foods of one dataset. A food with a code is matched
  /// by that code, and a food without one by name. Custom foods and foods of
  /// other datasets are never touched.
  Future<FoodImportOutcome> _upsertDatasetFoods(
    int datasetId,
    List<FoodDraft> foods,
  ) async {
    final current = await (_db.select(
      _db.foods,
    )..where((f) => f.datasetId.equals(datasetId))).get();
    final byRef = <String, int>{};
    final byName = <String, int>{};
    for (final f in current) {
      if (f.sourceRef != null) {
        byRef[f.sourceRef!] = f.id;
      } else {
        byName[f.name.toLowerCase()] = f.id;
      }
    }

    var added = 0;
    var updated = 0;
    for (final draft in foods) {
      final ref = _blankToNull(draft.sourceRef);
      final key = draft.name.trim().toLowerCase();
      final foodId = ref != null ? byRef[ref] : byName[key];
      final row = _foodCompanion(draft, datasetId: datasetId);
      if (foodId == null) {
        final id = await _db.into(_db.foods).insert(row);
        if (ref != null) {
          byRef[ref] = id;
        } else {
          byName[key] = id;
        }
        await _replaceServings(id, draft.servings);
        added++;
      } else {
        await (_db.update(
          _db.foods,
        )..where((f) => f.id.equals(foodId))).write(row);
        await _replaceServings(foodId, draft.servings);
        updated++;
      }
    }
    return FoodImportOutcome(
      datasetId: datasetId,
      added: added,
      updated: updated,
    );
  }

  @override
  Future<FoodImportOutcome> replaceBundledDataset(
    FoodDatasetInfo info,
    List<FoodDraft> foods,
  ) {
    return _db.transaction(() async {
      final name = info.name.trim();
      final companion = FoodDatasetsCompanion(
        name: Value(name),
        version: Value(_blankToNull(info.version)),
        publisher: Value(_blankToNull(info.publisher)),
        licence: Value(_blankToNull(info.licence)),
        url: Value(_blankToNull(info.url)),
        importedAt: Value(DateTime.now()),
      );
      // One dataset row per name. Its version changes in place, so the foods
      // are updated rather than copied into a second dataset.
      final existing =
          await (_db.select(_db.foodDatasets)
                ..where((d) => d.name.lower().equals(name.toLowerCase()))
                ..orderBy([(d) => OrderingTerm.asc(d.id)])
                ..limit(1))
              .getSingleOrNull();
      final int datasetId;
      if (existing == null) {
        datasetId = await _db.into(_db.foodDatasets).insert(companion);
      } else {
        datasetId = existing.id;
        await (_db.update(
          _db.foodDatasets,
        )..where((d) => d.id.equals(datasetId))).write(companion);
      }

      final outcome = await _upsertDatasetFoods(datasetId, foods);

      // Foods the new version no longer lists are removed. Meals that used
      // them keep their logged values (the link is cleared).
      final keep = [for (final f in foods) ?_blankToNull(f.sourceRef)];
      if (keep.isNotEmpty) {
        await (_db.delete(_db.foods)..where(
              (f) => f.datasetId.equals(datasetId) & f.sourceRef.isNotIn(keep),
            ))
            .go();
      }
      return outcome;
    });
  }

  @override
  Stream<List<String>> watchCategories() {
    return _db
        .customSelect(
          'SELECT DISTINCT category FROM foods '
          'WHERE category IS NOT NULL ORDER BY category',
          readsFrom: {_db.foods},
        )
        .watch()
        .map((rows) => [for (final r in rows) r.read<String>('category')]);
  }

  @override
  Future<FoodDataset?> datasetNamed(String name) async {
    final row =
        await (_db.select(_db.foodDatasets)
              ..where((d) => d.name.lower().equals(name.trim().toLowerCase()))
              ..orderBy([(d) => OrderingTerm.asc(d.id)])
              ..limit(1))
            .getSingleOrNull();
    if (row == null) return null;
    final count = _db.foods.id.count();
    final foodCount =
        await (_db.selectOnly(_db.foods)
              ..addColumns([count])
              ..where(_db.foods.datasetId.equals(row.id)))
            .map((r) => r.read(count) ?? 0)
            .getSingle();
    return FoodDataset(
      id: row.id,
      info: FoodDatasetInfo(
        name: row.name,
        version: row.version,
        publisher: row.publisher,
        licence: row.licence,
        url: row.url,
      ),
      importedAt: row.importedAt,
      foodCount: foodCount,
    );
  }

  @override
  Future<void> deleteDataset(int id) async {
    await (_db.delete(_db.foodDatasets)..where((d) => d.id.equals(id))).go();
  }
}
