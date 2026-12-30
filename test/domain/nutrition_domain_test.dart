import 'package:flutter_test/flutter_test.dart';
import 'package:nokkam/domain/models/food.dart';
import 'package:nokkam/domain/models/meal.dart';
import 'package:nokkam/domain/models/nutrients.dart';
import 'package:nokkam/domain/services/csv_reader.dart';
import 'package:nokkam/domain/services/food_import_parser.dart';
import 'package:nokkam/domain/services/nutrient_math.dart';
import 'package:nokkam/domain/services/nutrition_validators.dart';

// All numbers in this file are made-up test fixtures. They are not food data
// and never reach the app.

void main() {
  group('Nutrients and totals', () {
    test('scaling keeps unknown values unknown, never zero', () {
      const n = Nutrients(calories: 100, proteinG: 10);
      final s = n.scaled(1.5);
      expect(s.calories, 150);
      expect(s.proteinG, 15);
      expect(s.fatG, isNull);
      expect(s.fibreG, isNull);
    });

    test('totals sum known values and count missing ones', () {
      final totals = NutrientTotals.of(const [
        Nutrients(calories: 100, proteinG: 5, fibreG: 2),
        Nutrients(calories: 50),
        Nutrients.unknown,
      ]);
      expect(totals.entryCount, 3);
      expect(totals.valueOf(NutrientKind.calories), 150);
      expect(totals.valueOf(NutrientKind.protein), 5);
      expect(totals.missingOf(NutrientKind.calories), 1);
      expect(totals.missingOf(NutrientKind.protein), 2);
      expect(totals.missingOf(NutrientKind.fibre), 2);
      expect(totals.incompleteKinds, contains(NutrientKind.fat));
    });

    test('an empty day has zero totals and nothing missing', () {
      final totals = NutrientTotals.of(const []);
      expect(totals.entryCount, 0);
      expect(totals.valueOf(NutrientKind.calories), 0);
      expect(totals.incompleteKinds, isEmpty);
    });
  });

  group('NutrientMath', () {
    const food = Food(
      id: 1,
      name: 'Test food',
      per100: Nutrients(calories: 200, proteinG: 10, fibreG: 4),
      servings: [
        FoodServing(id: 1, label: 'piece', baseAmount: 50, isDefault: true),
      ],
    );

    test('values scale from per-100 to the amount eaten', () {
      final n = NutrientMath.forAmount(food.per100, 50);
      expect(n.calories, 100);
      expect(n.proteinG, 5);
      expect(n.carbsG, isNull);
    });

    test('fractional servings are supported', () {
      final draft = NutrientMath.draftFromFood(
        food: food,
        serving: NutrientMath.optionsFor(food).first,
        quantity: 1.5,
        mealType: MealType.lunch,
        loggedAt: DateTime(2025, 1, 15, 13),
      );
      expect(draft.nutrients.calories, 150);
      expect(draft.quantity, 1.5);
      expect(draft.servingLabel, 'piece');
      expect(draft.servingBaseAmount, 50);
      expect(draft.origin, EntryOrigin.custom);
    });

    test('the base unit (grams) is always offered', () {
      final options = NutrientMath.optionsFor(food);
      expect(options.last.label, 'g');
      expect(options.last.baseAmount, 1);
      final draft = NutrientMath.draftFromFood(
        food: food,
        serving: options.last,
        quantity: 120,
        mealType: MealType.dinner,
        loggedAt: DateTime(2025, 1, 15),
      );
      expect(draft.nutrients.calories, closeTo(240, 1e-9));
    });

    test('a food with no servings still offers grams', () {
      const bare = Food(id: 2, name: 'Bare', basis: FoodBasis.millilitre);
      final options = NutrientMath.optionsFor(bare);
      expect(options.single.label, 'ml');
    });

    test('rescale uses the entry snapshot, not the current food', () {
      final entry = MealEntry(
        id: 1,
        name: 'Test food',
        mealType: MealType.lunch,
        loggedAt: _noon,
        nutrients: const Nutrients(calories: 100, proteinG: 5),
        quantity: 1,
        servingLabel: 'piece',
        servingBaseAmount: 50,
      );
      final n = NutrientMath.rescale(
        entry,
        quantity: 3,
        servingBaseAmount: 50,
      )!;
      expect(n.calories, 300);
      expect(n.proteinG, 15);
      expect(n.fatG, isNull);
    });

    test('rescale is not possible without a known portion', () {
      final entry = MealEntry(
        id: 1,
        name: 'Manual',
        mealType: MealType.lunch,
        loggedAt: _noon,
        nutrients: const Nutrients(calories: 100),
      );
      expect(
        NutrientMath.rescale(entry, quantity: 2, servingBaseAmount: 10),
        isNull,
      );
    });

    test('per-serving values convert to per-100 values', () {
      final n = NutrientMath.per100FromServing(
        const Nutrients(calories: 60, proteinG: 3),
        30,
      );
      expect(n.calories, closeTo(200, 1e-9));
      expect(n.proteinG, closeTo(10, 1e-9));
    });

    test('quantities and portions are formatted compactly', () {
      expect(NutrientMath.formatQuantity(1.5), '1.5');
      expect(NutrientMath.formatQuantity(2), '2');
      expect(NutrientMath.formatQuantity(0.25), '0.25');
      expect(NutrientMath.describePortion(1.5, 'idli'), '1.5 × idli');
      expect(NutrientMath.describePortion(150, 'g'), '150 g');
    });
  });

  group('DayNutrition', () {
    test('remaining calories and progress follow the target', () {
      final day = DayNutrition(
        day: DateTime(2025, 1, 15),
        entries: [
          MealEntry(
            id: 1,
            name: 'a',
            mealType: MealType.lunch,
            loggedAt: _noon,
            nutrients: const Nutrients(calories: 600, proteinG: 30),
          ),
        ],
        targets: const NutritionTargetValues(calories: 2000, proteinG: 60),
      );
      expect(day.remainingCalories, 1400);
      expect(day.fractionOf(NutrientKind.protein), 0.5);
      expect(day.fractionOf(NutrientKind.fat), isNull);
    });

    test('no target means no remaining value', () {
      final day = DayNutrition(day: DateTime(2025, 1, 15), entries: const []);
      expect(day.remainingCalories, isNull);
      expect(day.targets.hasAny, isFalse);
    });

    test('over target gives a negative remainder and a full bar', () {
      final day = DayNutrition(
        day: DateTime(2025, 1, 15),
        entries: [
          MealEntry(
            id: 1,
            name: 'a',
            mealType: MealType.lunch,
            loggedAt: _noon,
            nutrients: const Nutrients(calories: 2500),
          ),
        ],
        targets: const NutritionTargetValues(calories: 2000),
      );
      expect(day.remainingCalories, -500);
      expect(day.fractionOf(NutrientKind.calories), 1);
    });
  });

  group('MealType', () {
    test('suggests a type for the time of day', () {
      expect(MealType.forTime(DateTime(2025, 1, 1, 8)), MealType.breakfast);
      expect(MealType.forTime(DateTime(2025, 1, 1, 13)), MealType.lunch);
      expect(MealType.forTime(DateTime(2025, 1, 1, 16)), MealType.snack);
      expect(MealType.forTime(DateTime(2025, 1, 1, 20)), MealType.dinner);
    });

    test('unknown stored values read back as other', () {
      expect(MealType.fromName('snack'), MealType.snack);
      expect(MealType.fromName('whatever'), MealType.other);
      expect(MealType.snack.label, 'Snacks');
    });
  });

  group('NutritionValidators', () {
    test('quantity accepts fractions and a decimal comma', () {
      expect(NutritionValidators.quantity('1.5'), isNull);
      expect(NutritionValidators.quantity('1,5'), isNull);
      expect(NutritionValidators.quantity('0'), isNotNull);
      expect(NutritionValidators.quantity(''), isNotNull);
      expect(NutritionValidators.quantity('abc'), isNotNull);
      expect(NutritionValidators.quantity('-1'), isNotNull);
    });

    test('entry nutrients are optional and range checked', () {
      expect(
        NutritionValidators.entryNutrient('', NutrientKind.protein),
        isNull,
      );
      expect(
        NutritionValidators.entryNutrient('12.5', NutrientKind.protein),
        isNull,
      );
      expect(
        NutritionValidators.entryNutrient('-1', NutrientKind.protein),
        isNotNull,
      );
      expect(
        NutritionValidators.entryNutrient('30000', NutrientKind.calories),
        isNotNull,
      );
    });

    test('food values per 100 g cannot exceed 100 g', () {
      expect(
        NutritionValidators.foodNutrient('101', NutrientKind.fat),
        isNotNull,
      );
      expect(
        NutritionValidators.foodNutrient('900', NutrientKind.calories),
        isNull,
      );
      expect(
        NutritionValidators.foodNutrient(
          '',
          NutrientKind.calories,
          requiredValue: true,
        ),
        isNotNull,
      );
    });

    test('targets must be above zero, and blank clears them', () {
      expect(NutritionValidators.target('', NutrientKind.calories), isNull);
      expect(NutritionValidators.target('0', NutrientKind.calories), isNotNull);
      expect(NutritionValidators.target('2000', NutrientKind.calories), isNull);
    });

    test('names and serving fields are checked', () {
      expect(NutritionValidators.name('  '), isNotNull);
      expect(NutritionValidators.name('Idli'), isNull);
      expect(NutritionValidators.servingLabel('', required: false), isNull);
      expect(NutritionValidators.servingLabel(''), isNotNull);
      expect(NutritionValidators.servingAmount('0'), isNotNull);
      expect(NutritionValidators.servingAmount('39'), isNull);
    });

    test('blank optional text parses to null, not zero', () {
      expect(NutritionValidators.parseOptional(''), isNull);
      expect(NutritionValidators.parseOptional(' 3,5 '), 3.5);
    });
  });

  group('CsvReader', () {
    test('handles quotes, embedded commas, newlines and CRLF', () {
      final rows = CsvReader.parse(
        'a,b,c\r\n"x, y","say ""hi""","line1\nline2"\r\n',
      );
      expect(rows, hasLength(2));
      expect(rows[1], ['x, y', 'say "hi"', 'line1\nline2']);
    });

    test('strips a BOM and detects a semicolon delimiter', () {
      final rows = CsvReader.parse('\uFEFFname;kcal\nA;10\n');
      expect(rows.first, ['name', 'kcal']);
      expect(rows[1], ['A', '10']);
    });

    test('keeps empty cells and skips blank lines', () {
      final rows = CsvReader.parse('a,b,c\n1,,3\n\n4,5,\n');
      expect(rows, [
        ['a', 'b', 'c'],
        ['1', '', '3'],
        ['4', '5', ''],
      ]);
    });
  });

  group('FoodImportParser CSV', () {
    test('reads foods and keeps blank or NA values unknown', () {
      final p = FoodImportParser.parse(
        'name,calories_per_100,protein_per_100,carbs_per_100,fat_per_100,'
        'fibre_per_100,source_ref\n'
        'Test A,100,5,NA,,Tr,T1\n',
      );
      expect(p.fatalError, isNull);
      expect(p.skipped, isEmpty);
      final f = p.foods.single;
      expect(f.name, 'Test A');
      expect(f.per100.calories, 100);
      expect(f.per100.proteinG, 5);
      expect(f.per100.carbsG, isNull);
      expect(f.per100.fatG, isNull);
      expect(f.per100.fibreG, isNull);
      expect(f.sourceRef, 'T1');
    });

    test('rejects rows without energy, with bad numbers or out of range', () {
      final p = FoodImportParser.parse(
        'name,calories,protein\n'
        'No energy,,5\n'
        'Bad number,abc,5\n'
        'Too high,5000,5\n'
        'Negative,100,-3\n'
        'Fine,100,5\n',
      );
      expect(p.foods.map((f) => f.name), ['Fine']);
      expect(p.skipped.map((s) => s.row), [2, 3, 4, 5]);
      expect(p.skipped.every((s) => s.reason.isNotEmpty), isTrue);
    });

    test('skips duplicates inside the file', () {
      final p = FoodImportParser.parse(
        'name,calories,source_ref\nA,10,X1\nB,20,X1\n',
      );
      expect(p.foods, hasLength(1));
      expect(p.skipped.single.reason, contains('Duplicate'));
    });

    test('a stated serving size is kept as from the source', () {
      final p = FoodImportParser.parse(
        'name,calories,serving_label,serving_amount\nA,100,piece,40\n',
      );
      final s = p.foods.single.servings.single;
      expect(s.label, 'piece');
      expect(s.baseAmount, 40);
      expect(s.origin, ServingOrigin.source);
    });

    test('a serving with no size is dropped, never guessed', () {
      final p = FoodImportParser.parse(
        'name,calories,serving_label,serving_amount\nA,100,piece,\n',
      );
      expect(p.foods.single.servings, isEmpty);
    });

    test('INDB layout derives the serving size and marks it derived', () {
      final p = FoodImportParser.parse(
        'food_code,food_name,energy_kcal,carb_g,protein_g,fat_g,fibre_g,'
        'servings_unit,unit_serving_energy_kcal,unit_serving_protein_g\n'
        'T1,Test dish,20,3,1,0.5,0.2,bowl,40,2\n',
      );
      final f = p.foods.single;
      expect(f.name, 'Test dish');
      expect(f.sourceRef, 'T1');
      final s = f.servings.single;
      expect(s.label, 'bowl');
      expect(s.baseAmount, 200);
      expect(s.origin, ServingOrigin.derived);
      expect(p.derivedServingCount, 1);
    });

    test('an inconsistent derived serving is not stored', () {
      // Energy implies 200 g, protein implies 400 g.
      final p = FoodImportParser.parse(
        'food_code,food_name,energy_kcal,protein_g,servings_unit,'
        'unit_serving_energy_kcal,unit_serving_protein_g\n'
        'T1,Test dish,20,1,bowl,40,4\n',
      );
      expect(p.foods, hasLength(1));
      expect(p.foods.single.servings, isEmpty);
    });

    test('fails clearly without the required columns', () {
      final p = FoodImportParser.parse('foo,bar\n1,2\n');
      expect(p.fatalError, isNotNull);
      expect(p.hasFoods, isFalse);
    });

    test('fails clearly on an empty file', () {
      expect(FoodImportParser.parse('   ').fatalError, isNotNull);
    });
  });

  group('FoodImportParser JSON', () {
    test('reads dataset details, foods and servings', () {
      final p = FoodImportParser.parse('''
{
  "dataset": {"name": "Test set", "version": "1", "licence": "CC0", "url": "https://example.com"},
  "foods": [
    {"name": "A", "sourceRef": "A1", "basis": "ml",
     "per100": {"calories": 50, "protein": 1.5, "fibre": null},
     "servings": [{"label": "cup", "amount": 240, "default": true}]}
  ]
}''');
      expect(p.dataset!.name, 'Test set');
      expect(p.dataset!.licence, 'CC0');
      final f = p.foods.single;
      expect(f.basis, FoodBasis.millilitre);
      expect(f.per100.proteinG, 1.5);
      expect(f.per100.fibreG, isNull);
      expect(f.per100.carbsG, isNull);
      expect(f.servings.single.baseAmount, 240);
      expect(f.servings.single.isDefault, isTrue);
    });

    test('accepts a bare list and reports bad rows', () {
      final p = FoodImportParser.parse('''
[
  {"name": "Good", "per100": {"calories": 10}},
  {"name": "No energy", "per100": {"protein": 1}},
  "not an object"
]''');
      expect(p.foods.single.name, 'Good');
      expect(p.skipped.map((s) => s.row), [2, 3]);
      expect(p.dataset, isNull);
    });

    test('malformed JSON is a clear failure, not a crash', () {
      expect(FoodImportParser.parse('{"foods": [').fatalError, isNotNull);
    });
  });
}

final _noon = DateTime(2025, 1, 15, 12);
