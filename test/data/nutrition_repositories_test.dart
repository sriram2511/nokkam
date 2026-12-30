import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nokkam/data/database/app_database.dart';
import 'package:nokkam/data/repositories/drift_nutrition_repositories.dart';
import 'package:nokkam/domain/models/food.dart';
import 'package:nokkam/domain/models/meal.dart';
import 'package:nokkam/domain/models/nutrients.dart';
import 'package:nokkam/domain/services/nutrient_math.dart';

import '../helpers/legacy_health_schema.dart';
import '../helpers/legacy_schema.dart';

// All numbers here are made-up test fixtures. They are not food data and never
// reach the app.

void main() {
  // The migration test opens a second database on purpose.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late DriftNutritionRepository nutrition;
  late DriftFoodRepository foods;
  final jan15 = DateTime(2025, 1, 15);

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    nutrition = DriftNutritionRepository(db);
    foods = DriftFoodRepository(db);
  });
  tearDown(() => db.close());

  Future<List<MealEntry>> entriesOn(DateTime day) =>
      nutrition.watchEntries(from: day, to: day).first;

  MealEntryDraft manual(
    String name, {
    Nutrients nutrients = const Nutrients(calories: 100),
    DateTime? at,
    MealType type = MealType.lunch,
  }) => MealEntryDraft(
    name: name,
    mealType: type,
    loggedAt: at ?? DateTime(2025, 1, 15, 12),
    nutrients: nutrients,
  );

  group('meal entries', () {
    test('add, edit and delete', () async {
      final id = await nutrition.addEntry(
        manual('Test meal', nutrients: const Nutrients(calories: 300)),
      );
      expect((await entriesOn(jan15)).single.name, 'Test meal');

      await nutrition.updateEntry(
        id,
        manual(
          'Renamed',
          nutrients: const Nutrients(calories: 450, proteinG: 20),
          type: MealType.dinner,
        ),
      );
      final edited = (await entriesOn(jan15)).single;
      expect(edited.id, id);
      expect(edited.name, 'Renamed');
      expect(edited.mealType, MealType.dinner);
      expect(edited.nutrients.calories, 450);
      expect(edited.nutrients.proteinG, 20);

      await nutrition.deleteEntry(id);
      expect(await entriesOn(jan15), isEmpty);
    });

    test('unknown nutrients stay null and are never stored as zero', () async {
      await nutrition.addEntry(
        manual('Only energy', nutrients: const Nutrients(calories: 120)),
      );
      final e = (await entriesOn(jan15)).single;
      expect(e.nutrients.calories, 120);
      expect(e.nutrients.proteinG, isNull);
      expect(e.nutrients.carbsG, isNull);
      expect(e.nutrients.fatG, isNull);
      expect(e.nutrients.fibreG, isNull);
    });

    test('an explicit zero is kept as zero', () async {
      await nutrition.addEntry(
        manual('Zero fat', nutrients: const Nutrients(calories: 10, fatG: 0)),
      );
      expect((await entriesOn(jan15)).single.nutrients.fatG, 0);
    });

    test('entries are limited to their day and ordered by time', () async {
      await nutrition.addEntry(manual('Late', at: DateTime(2025, 1, 15, 20)));
      await nutrition.addEntry(manual('Early', at: DateTime(2025, 1, 15, 8)));
      await nutrition.addEntry(
        manual('Other day', at: DateTime(2025, 1, 16, 9)),
      );
      expect((await entriesOn(jan15)).map((e) => e.name), ['Early', 'Late']);
      final both = await nutrition
          .watchEntries(from: jan15, to: DateTime(2025, 1, 16))
          .first;
      expect(both, hasLength(3));
    });

    test('the dashboard summary treats unknown nutrients as absent', () async {
      await nutrition.addEntry(
        manual('A', nutrients: const Nutrients(calories: 100, proteinG: 5)),
      );
      await nutrition.addEntry(
        manual('B', nutrients: const Nutrients(calories: 50)),
      );
      final s = await nutrition.watchDailySummary(jan15).first;
      expect(s.mealCount, 2);
      expect(s.calories, 150);
      expect(s.proteinG, 5);
    });
  });

  group('snapshots', () {
    test('editing a food does not change entries already logged', () async {
      final foodId = await foods.addCustomFood(
        const FoodDraft(
          name: 'Test food',
          per100: Nutrients(calories: 200, proteinG: 10),
          servings: [ServingDraft(label: 'piece', baseAmount: 50)],
        ),
      );
      final food = (await foods.getFood(foodId))!;
      await nutrition.addEntry(
        NutrientMath.draftFromFood(
          food: food,
          serving: NutrientMath.optionsFor(food).first,
          quantity: 2,
          mealType: MealType.lunch,
          loggedAt: DateTime(2025, 1, 15, 12),
        ),
      );

      await foods.updateCustomFood(
        foodId,
        const FoodDraft(
          name: 'Test food v2',
          per100: Nutrients(calories: 999, proteinG: 99),
        ),
      );

      final e = (await entriesOn(jan15)).single;
      expect(e.name, 'Test food');
      expect(e.nutrients.calories, 200); // 2 x 50 g at 200 kcal per 100 g
      expect(e.nutrients.proteinG, 10);
      expect(e.foodId, foodId);
      expect(e.origin, EntryOrigin.custom);
      expect(e.quantity, 2);
      expect(e.servingLabel, 'piece');
    });

    test('deleting a food keeps the entry and its values', () async {
      final foodId = await foods.addCustomFood(
        const FoodDraft(name: 'Gone', per100: Nutrients(calories: 100)),
      );
      final food = (await foods.getFood(foodId))!;
      await nutrition.addEntry(
        NutrientMath.draftFromFood(
          food: food,
          serving: NutrientMath.optionsFor(food).last,
          quantity: 150,
          mealType: MealType.snack,
          loggedAt: DateTime(2025, 1, 15, 16),
        ),
      );

      await foods.deleteFood(foodId);

      final e = (await entriesOn(jan15)).single;
      expect(e.foodId, isNull);
      expect(e.name, 'Gone');
      expect(e.nutrients.calories, 150);
    });
  });

  group('targets', () {
    test('none until saved', () async {
      expect(
        await nutrition.watchTargets(jan15).first,
        NutritionTargetValues.none,
      );
    });

    test('apply from their date and not to earlier days', () async {
      await nutrition.saveTargets(
        const NutritionTargetValues(calories: 2000, proteinG: 60),
        effectiveFrom: jan15,
      );
      expect((await nutrition.watchTargets(jan15).first).calories, 2000);
      expect(
        (await nutrition.watchTargets(DateTime(2025, 1, 20)).first).proteinG,
        60,
      );
      expect(
        await nutrition.watchTargets(DateTime(2025, 1, 14)).first,
        NutritionTargetValues.none,
      );
    });

    test('a later change leaves earlier days with the old target', () async {
      await nutrition.saveTargets(
        const NutritionTargetValues(calories: 2000),
        effectiveFrom: jan15,
      );
      await nutrition.saveTargets(
        const NutritionTargetValues(calories: 1800),
        effectiveFrom: DateTime(2025, 2, 1),
      );
      expect((await nutrition.watchTargets(jan15).first).calories, 2000);
      expect(
        (await nutrition.watchTargets(DateTime(2025, 2, 1)).first).calories,
        1800,
      );
    });

    test(
      'saving again on the same day replaces it, and blank clears',
      () async {
        await nutrition.saveTargets(
          const NutritionTargetValues(calories: 2000, fibreG: 30),
          effectiveFrom: jan15,
        );
        await nutrition.saveTargets(
          const NutritionTargetValues(calories: 2100),
          effectiveFrom: jan15,
        );
        final t = await nutrition.watchTargets(jan15).first;
        expect(t.calories, 2100);
        expect(t.fibreG, isNull);
        expect(await db.select(db.nutritionTargets).get(), hasLength(1));
      },
    );

    test('the dashboard summary reads the calorie target', () async {
      await nutrition.saveTargets(
        const NutritionTargetValues(calories: 1900),
        effectiveFrom: jan15,
      );
      expect(
        (await nutrition.watchDailySummary(jan15).first).targetCalories,
        1900,
      );
    });
  });

  group('custom foods', () {
    test('create with servings, one of them the default', () async {
      final id = await foods.addCustomFood(
        const FoodDraft(
          name: 'Test porridge',
          localName: 'Test kanji',
          category: 'Grain',
          per100: Nutrients(calories: 70, proteinG: 2),
          servings: [
            ServingDraft(label: 'bowl', baseAmount: 250),
            ServingDraft(label: 'cup', baseAmount: 150, isDefault: true),
            ServingDraft(label: 'BOWL', baseAmount: 1), // duplicate label
          ],
        ),
      );
      final f = (await foods.getFood(id))!;
      expect(f.isCustom, isTrue);
      expect(f.sourceLabel, 'Custom');
      expect(f.per100.fatG, isNull);
      expect(f.servings.map((s) => s.label), ['cup', 'bowl']);
      expect(f.defaultServing!.label, 'cup');
      expect(f.servings.where((s) => s.isDefault), hasLength(1));
    });

    test('edit replaces values and servings', () async {
      final id = await foods.addCustomFood(
        const FoodDraft(
          name: 'Old',
          per100: Nutrients(calories: 10),
          servings: [ServingDraft(label: 'a', baseAmount: 1)],
        ),
      );
      await foods.updateCustomFood(
        id,
        const FoodDraft(
          name: 'New',
          basis: FoodBasis.millilitre,
          per100: Nutrients(calories: 20, fatG: 1),
          servings: [ServingDraft(label: 'glass', baseAmount: 200)],
        ),
      );
      final f = (await foods.getFood(id))!;
      expect(f.name, 'New');
      expect(f.basis, FoodBasis.millilitre);
      expect(f.per100.fatG, 1);
      expect(f.servings.single.label, 'glass');
    });

    test('delete removes the food and its servings', () async {
      final id = await foods.addCustomFood(
        const FoodDraft(
          name: 'Temp',
          per100: Nutrients(calories: 10),
          servings: [ServingDraft(label: 'a', baseAmount: 1)],
        ),
      );
      await foods.deleteFood(id);
      expect(await foods.getFood(id), isNull);
      expect(await db.select(db.foodServings).get(), isEmpty);
    });

    test('the custom list excludes dataset foods', () async {
      await foods.addCustomFood(
        const FoodDraft(name: 'Mine', per100: Nutrients(calories: 1)),
      );
      await foods.importDataset(const FoodDatasetInfo(name: 'Set A'), const [
        FoodDraft(name: 'Theirs', per100: Nutrients(calories: 1)),
      ]);
      final custom = await foods.watchCustomFoods().first;
      expect(custom.map((f) => f.name), ['Mine']);
    });
  });

  group('search', () {
    setUp(() async {
      for (final n in [
        'Test rice',
        'Test curd rice',
        'Fried rice',
        'Rice flour',
        'Test dosa',
      ]) {
        await foods.addCustomFood(
          FoodDraft(
            name: n,
            localName: n == 'Test dosa' ? 'Test dosai' : null,
            per100: const Nutrients(calories: 100),
          ),
        );
      }
    });

    Future<List<String>> names(String q) async =>
        (await foods.watchSearch(q).first).map((f) => f.name).toList();

    test('is case-insensitive and matches anywhere in the name', () async {
      expect(await names('CURD'), ['Test curd rice']);
      expect(await names('rice'), hasLength(4));
    });

    test('every word must match', () async {
      expect(await names('curd rice'), ['Test curd rice']);
      expect(await names('rice dosa'), isEmpty);
    });

    test('names that start with the query come first', () async {
      final r = await names('rice');
      expect(r.first, 'Rice flour');
    });

    test('matches the local name', () async {
      expect(await names('dosai'), ['Test dosa']);
    });

    test('a blank query returns nothing', () async {
      expect(await names('   '), isEmpty);
    });

    test('percent and underscore are matched literally', () async {
      expect(await names('%'), isEmpty);
      expect(await names('_'), isEmpty);
    });

    test('results include servings and source', () async {
      await foods.importDataset(
        const FoodDatasetInfo(name: 'Test Databank', version: '1'),
        const [
          FoodDraft(
            name: 'Unique dish',
            sourceRef: 'U1',
            per100: Nutrients(calories: 50),
            servings: [
              ServingDraft(
                label: 'bowl',
                baseAmount: 200,
                origin: ServingOrigin.derived,
              ),
            ],
          ),
        ],
      );
      final f = (await foods.watchSearch('unique').first).single;
      expect(f.isCustom, isFalse);
      expect(f.sourceLabel, 'Test Databank');
      expect(f.sourceRef, 'U1');
      expect(f.servings.single.origin, ServingOrigin.derived);
    });
  });

  group('dataset import', () {
    const info = FoodDatasetInfo(
      name: 'Test Databank',
      version: '2024',
      publisher: 'Test Org',
      licence: 'CC0',
      url: 'https://example.com',
    );

    test('stores the dataset details and keeps unknown values null', () async {
      final outcome = await foods.importDataset(info, const [
        FoodDraft(
          name: 'Food A',
          sourceRef: 'A1',
          per100: Nutrients(calories: 100, proteinG: 4),
        ),
        FoodDraft(
          name: 'Food B',
          sourceRef: 'B1',
          per100: Nutrients(calories: 50, fibreG: 0),
        ),
      ]);
      expect(outcome.added, 2);
      expect(outcome.updated, 0);

      final sets = await foods.watchDatasets().first;
      expect(sets.single.name, 'Test Databank');
      expect(sets.single.info.licence, 'CC0');
      expect(sets.single.info.version, '2024');
      expect(sets.single.foodCount, 2);

      final a = (await foods.watchSearch('food a').first).single;
      expect(a.per100.fatG, isNull);
      final b = (await foods.watchSearch('food b').first).single;
      expect(b.per100.fibreG, 0);
    });

    test('importing again updates foods instead of duplicating them', () async {
      await foods.importDataset(info, const [
        FoodDraft(
          name: 'Food A',
          sourceRef: 'A1',
          per100: Nutrients(calories: 100),
        ),
      ]);
      final outcome = await foods.importDataset(info, const [
        FoodDraft(
          name: 'Food A renamed',
          sourceRef: 'A1',
          per100: Nutrients(calories: 110),
        ),
        FoodDraft(
          name: 'Food C',
          sourceRef: 'C1',
          per100: Nutrients(calories: 10),
        ),
      ]);
      expect(outcome.added, 1);
      expect(outcome.updated, 1);
      expect(await foods.watchDatasets().first, hasLength(1));
      final all = await db.select(db.foods).get();
      expect(all, hasLength(2));
      expect(all.firstWhere((f) => f.sourceRef == 'A1').caloriesPer100, 110);
    });

    test('foods with no code are matched by name', () async {
      await foods.importDataset(info, const [
        FoodDraft(name: 'No code', per100: Nutrients(calories: 1)),
      ]);
      final outcome = await foods.importDataset(info, const [
        FoodDraft(name: 'NO CODE', per100: Nutrients(calories: 2)),
      ]);
      expect(outcome.updated, 1);
      expect(await db.select(db.foods).get(), hasLength(1));
    });

    test('a different version is a separate dataset', () async {
      await foods.importDataset(info, const [
        FoodDraft(name: 'A', sourceRef: 'A1', per100: Nutrients(calories: 1)),
      ]);
      await foods.importDataset(
        const FoodDatasetInfo(name: 'Test Databank', version: '2025'),
        const [
          FoodDraft(name: 'A', sourceRef: 'A1', per100: Nutrients(calories: 1)),
        ],
      );
      expect(await foods.watchDatasets().first, hasLength(2));
    });

    test(
      'deleting a dataset removes its foods and keeps logged meals',
      () async {
        await foods.importDataset(info, const [
          FoodDraft(
            name: 'Food A',
            sourceRef: 'A1',
            per100: Nutrients(calories: 100),
            servings: [ServingDraft(label: 'bowl', baseAmount: 100)],
          ),
        ]);
        final food = (await foods.watchSearch('food a').first).single;
        await nutrition.addEntry(
          NutrientMath.draftFromFood(
            food: food,
            serving: NutrientMath.optionsFor(food).first,
            quantity: 2,
            mealType: MealType.lunch,
            loggedAt: DateTime(2025, 1, 15, 12),
          ),
        );
        final datasetId = (await foods.watchDatasets().first).single.id;

        await foods.deleteDataset(datasetId);

        expect(await db.select(db.foods).get(), isEmpty);
        expect(await db.select(db.foodServings).get(), isEmpty);
        final e = (await entriesOn(jan15)).single;
        expect(e.foodId, isNull);
        expect(e.nutrients.calories, 200);
        expect(e.origin, EntryOrigin.dataset);
        expect(e.sourceName, 'Test Databank');
        expect(e.sourceRef, 'A1');
      },
    );

    test('a dataset food cannot be edited as a custom food', () async {
      await foods.importDataset(info, const [
        FoodDraft(
          name: 'Food A',
          sourceRef: 'A1',
          per100: Nutrients(calories: 100),
        ),
      ]);
      final id = (await db.select(db.foods).get()).single.id;
      await foods.updateCustomFood(
        id,
        const FoodDraft(name: 'Hacked', per100: Nutrients(calories: 1)),
      );
      expect((await db.select(db.foods).get()).single.name, 'Food A');
    });
  });

  group('recent foods', () {
    test('lists foods from the latest meals first, once each', () async {
      final a = await foods.addCustomFood(
        const FoodDraft(name: 'Food A', per100: Nutrients(calories: 1)),
      );
      final b = await foods.addCustomFood(
        const FoodDraft(name: 'Food B', per100: Nutrients(calories: 1)),
      );
      Future<void> log(int id, int hour) async {
        final f = (await foods.getFood(id))!;
        await nutrition.addEntry(
          NutrientMath.draftFromFood(
            food: f,
            serving: NutrientMath.optionsFor(f).last,
            quantity: 10,
            mealType: MealType.snack,
            loggedAt: DateTime(2025, 1, 15, hour),
          ),
        );
      }

      await log(a, 8);
      await log(b, 9);
      await log(a, 10);
      final recent = await foods.watchRecent().first;
      expect(recent.map((f) => f.name), ['Food A', 'Food B']);
    });
  });

  group('migration', () {
    test('schema 2 meals survive the upgrade to schema 3', () async {
      final upgraded = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            legacyHabitTablesSql.forEach(raw.execute);
            legacyHealthTablesSql.forEach(raw.execute);
            // The schema 2 shape of meals: NOT NULL nutrients.
            raw.execute('''
              CREATE TABLE meals (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL CHECK (length(name) BETWEEN 1 AND 120),
                meal_type TEXT NOT NULL DEFAULT 'other',
                logged_at INTEGER NOT NULL,
                calories REAL NOT NULL DEFAULT 0,
                protein_g REAL NOT NULL DEFAULT 0,
                carbs_g REAL NOT NULL DEFAULT 0,
                fat_g REAL NOT NULL DEFAULT 0,
                fibre_g REAL NOT NULL DEFAULT 0,
                created_at INTEGER NOT NULL DEFAULT (strftime('%s','now'))
              )
            ''');
            raw.execute('CREATE INDEX meals_logged_at ON meals (logged_at)');
            raw.execute(
              'CREATE TABLE nutrition_targets ('
              'id INTEGER PRIMARY KEY AUTOINCREMENT, '
              'effective_from TEXT NOT NULL, calories REAL, protein_g REAL, '
              'carbs_g REAL, fat_g REAL, fibre_g REAL)',
            );
            raw.execute(
              "INSERT INTO nutrition_targets (effective_from, calories) "
              "VALUES ('2025-01-01', 2000)",
            );
            // 2025-01-15 12:00 UTC.
            raw.execute(
              "INSERT INTO meals (name, meal_type, logged_at, calories, "
              "protein_g, carbs_g, fat_g, fibre_g) "
              "VALUES ('Old lunch', 'lunch', 1736942400, 350, 12, 40, 9, 3)",
            );
            raw.execute(
              "INSERT INTO meals (name, logged_at, calories) "
              "VALUES ('Old default', 1736946000, 80)",
            );
            raw.execute('PRAGMA user_version = 2');
          },
        ),
      );
      addTearDown(upgraded.close);

      final repo = DriftNutritionRepository(upgraded);
      final all = await repo
          .watchEntries(from: DateTime(2025, 1, 14), to: DateTime(2025, 1, 17))
          .first;
      expect(all, hasLength(2));

      final lunch = all.firstWhere((e) => e.name == 'Old lunch');
      expect(lunch.mealType, MealType.lunch);
      expect(lunch.nutrients.calories, 350);
      expect(lunch.nutrients.proteinG, 12);
      expect(lunch.nutrients.carbsG, 40);
      expect(lunch.nutrients.fatG, 9);
      expect(lunch.nutrients.fibreG, 3);
      expect(lunch.foodId, isNull);
      expect(lunch.origin, EntryOrigin.manual);

      final other = all.firstWhere((e) => e.name == 'Old default');
      expect(other.mealType, MealType.other);
      expect(other.nutrients.calories, 80);

      // The old target is untouched.
      expect((await repo.watchTargets(jan15).first).calories, 2000);

      // The index survived the rebuild.
      final index = await upgraded
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'index' "
            "AND name = 'meals_logged_at'",
          )
          .get();
      expect(index, hasLength(1));

      // The new shape works: unknown nutrients can now be stored.
      await repo.addEntry(
        MealEntryDraft(
          name: 'New',
          mealType: MealType.snack,
          loggedAt: DateTime(2025, 1, 15, 17),
          nutrients: const Nutrients(calories: 50),
        ),
      );
      final added = (await repo.watchEntries(from: jan15, to: jan15).first)
          .firstWhere((e) => e.name == 'New');
      expect(added.nutrients.fibreG, isNull);

      // And the food tables exist.
      final f = DriftFoodRepository(upgraded);
      final id = await f.addCustomFood(
        const FoodDraft(name: 'X', per100: Nutrients(calories: 1)),
      );
      expect(await f.getFood(id), isNotNull);
    });
  });
}
