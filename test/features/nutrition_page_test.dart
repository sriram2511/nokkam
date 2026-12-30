import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nokkam/app.dart';
import 'package:nokkam/core/theme/app_theme.dart';
import 'package:nokkam/data/providers.dart';
import 'package:nokkam/domain/models/food.dart';
import 'package:nokkam/domain/models/meal.dart';
import 'package:nokkam/domain/models/nutrients.dart';
import 'package:nokkam/domain/models/nutrition.dart';
import 'package:nokkam/domain/repositories/repositories.dart';
import 'package:nokkam/features/nutrition/nutrition_page.dart';

import '../helpers/fakes.dart';

// All numbers here are made-up test fixtures, not food data.

/// Wednesday 15 January 2025, 09:00 local time.
final _now = DateTime(2025, 1, 15, 9);

int _nextId = 1;

MealEntry _entry(
  String name, {
  MealType type = MealType.lunch,
  DateTime? at,
  Nutrients nutrients = const Nutrients(calories: 300),
  int? foodId,
  double? quantity,
  String? servingLabel,
  double? servingBaseAmount,
  EntryOrigin origin = EntryOrigin.manual,
  String? sourceName,
}) => MealEntry(
  id: _nextId++,
  name: name,
  mealType: type,
  loggedAt: at ?? DateTime(2025, 1, 15, 8),
  nutrients: nutrients,
  foodId: foodId,
  quantity: quantity,
  servingLabel: servingLabel,
  servingBaseAmount: servingBaseAmount,
  origin: origin,
  sourceName: sourceName,
);

const _testFood = Food(
  id: 7,
  name: 'Test food',
  per100: Nutrients(calories: 200, proteinG: 10),
  servings: [
    FoodServing(id: 70, label: 'piece', baseAmount: 50, isDefault: true),
  ],
);

class _Harness {
  _Harness({
    List<MealEntry> entries = const [],
    List<Food> foods = const [],
    NutritionTargetValues targets = NutritionTargetValues.none,
    PickedTextFile? file,
  }) : nutrition = FakeNutritionRepository(
         const NutritionDailySummary.empty(),
         entries,
         targets,
       ),
       foodRepo = FakeFoodRepository(foods: foods),
       fileSource = FakeFoodFileSource(file);

  final FakeNutritionRepository nutrition;
  final FakeFoodRepository foodRepo;
  final FakeFoodFileSource fileSource;

  List<Override> get _overrides => [
    clockProvider.overrideWithValue(() => _now),
    nutritionRepositoryProvider.overrideWithValue(nutrition),
    foodRepositoryProvider.overrideWithValue(foodRepo),
    foodFileSourceProvider.overrideWithValue(fileSource),
    settingsRepositoryProvider.overrideWithValue(FakeSettingsRepository()),
    habitRepositoryProvider.overrideWithValue(FakeHabitRepository()),
    priorityRepositoryProvider.overrideWithValue(FakePriorityRepository()),
    healthRepositoryProvider.overrideWithValue(FakeHealthRepository()),
    workoutRepositoryProvider.overrideWithValue(FakeWorkoutRepository()),
    screenTimeRepositoryProvider.overrideWithValue(FakeScreenTimeRepository()),
  ];

  void _size(WidgetTester tester) {
    tester.view.physicalSize = const Size(900, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> pumpPage(
    WidgetTester tester, {
    ThemeMode mode = ThemeMode.light,
  }) async {
    _size(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: _overrides,
        child: MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: mode,
          home: const NutritionPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpApp(WidgetTester tester) async {
    _size(tester);
    await tester.pumpWidget(
      ProviderScope(overrides: _overrides, child: const NokkamApp()),
    );
    await tester.pumpAndSettle();
  }
}

Finder _field(String label) => find.widgetWithText(TextFormField, label);

Future<void> _tapText(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).first);
  await tester.pumpAndSettle();
}

Future<void> _openLogSheet(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Log meal'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => _nextId = 1);

  group('day view', () {
    testWidgets('empty day shows the four meal groups and a targets prompt', (
      tester,
    ) async {
      await _Harness().pumpPage(tester);

      expect(find.text('Today'), findsOneWidget);
      for (final label in ['Breakfast', 'Lunch', 'Dinner', 'Snacks']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text('Nothing logged.'), findsNWidgets(4));
      expect(find.text('No calorie target set.'), findsOneWidget);
      expect(find.text('Set targets'), findsOneWidget);
      expect(find.text('Missing:', skipOffstage: false), findsNothing);
    });

    testWidgets('shows consumed, target, remaining and macros', (tester) async {
      await _Harness(
        entries: [
          _entry(
            'Test meal',
            nutrients: const Nutrients(
              calories: 600,
              proteinG: 30,
              carbsG: 80,
              fatG: 20,
              fibreG: 6,
            ),
          ),
        ],
        targets: const NutritionTargetValues(
          calories: 2000,
          proteinG: 60,
          carbsG: 250,
          fatG: 70,
          fibreG: 30,
        ),
      ).pumpPage(tester);

      expect(find.text('600'), findsOneWidget);
      expect(find.text('of 2,000 kcal'), findsOneWidget);
      expect(find.text('1,400 kcal remaining'), findsOneWidget);
      expect(find.text('30 / 60 g'), findsOneWidget);
      expect(find.text('80 / 250 g'), findsOneWidget);
      expect(find.text('20 / 70 g'), findsOneWidget);
      expect(find.text('6 / 30 g'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNWidgets(5));
    });

    testWidgets('over target is stated plainly', (tester) async {
      await _Harness(
        entries: [_entry('Big', nutrients: const Nutrients(calories: 2500))],
        targets: const NutritionTargetValues(calories: 2000),
      ).pumpPage(tester);
      expect(find.text('500 kcal over target'), findsOneWidget);
    });

    testWidgets('unknown values show a dash and are listed as missing', (
      tester,
    ) async {
      await _Harness(
        entries: [
          _entry('Only energy', nutrients: const Nutrients(calories: 120)),
        ],
      ).pumpPage(tester);

      expect(
        find.textContaining(
          'Calories 120 kcal · Protein — · Carbs — · Fat — · Fibre —',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Missing:'), findsOneWidget);
      expect(find.textContaining('protein in 1'), findsOneWidget);
    });

    testWidgets('entries are grouped under their meal type', (tester) async {
      await _Harness(
        entries: [
          _entry('Test idli', type: MealType.breakfast),
          _entry('Test curd rice', type: MealType.lunch),
          _entry('Test fruit', type: MealType.snack),
        ],
      ).pumpPage(tester);

      expect(find.text('Test idli'), findsOneWidget);
      expect(find.text('Test curd rice'), findsOneWidget);
      expect(find.text('Test fruit'), findsOneWidget);
      expect(find.text('Nothing logged.'), findsOneWidget); // dinner only
    });
  });

  group('targets', () {
    testWidgets('are saved from today and update the summary', (tester) async {
      final h = _Harness();
      await h.pumpPage(tester);

      await _tapText(tester, 'Set targets');
      await tester.enterText(_field('Calories (kcal)'), '2000');
      await tester.enterText(_field('Protein (g)'), '60');
      await tester.enterText(_field('Fibre (g)'), '30');
      await _tapText(tester, 'Save targets');

      expect(h.nutrition.targets.calories, 2000);
      expect(h.nutrition.targets.proteinG, 60);
      expect(h.nutrition.targets.fibreG, 30);
      expect(h.nutrition.targets.carbsG, isNull);
      expect(h.nutrition.targetsSavedFrom, DateTime(2025, 1, 15));
      expect(find.text('2,000 kcal remaining'), findsOneWidget);
      expect(find.text('of 2,000 kcal'), findsOneWidget);
    });

    testWidgets('reject invalid numbers', (tester) async {
      final h = _Harness();
      await h.pumpPage(tester);
      await _tapText(tester, 'Set targets');
      await tester.enterText(_field('Calories (kcal)'), '0');
      await tester.enterText(_field('Protein (g)'), 'abc');
      await _tapText(tester, 'Save targets');
      expect(find.textContaining('above 0'), findsOneWidget);
      expect(find.text('Enter a valid number'), findsOneWidget);
      expect(h.nutrition.targets.hasAny, isFalse);
    });

    testWidgets('existing targets are prefilled and can be cleared', (
      tester,
    ) async {
      final h = _Harness(
        targets: const NutritionTargetValues(calories: 1800, proteinG: 50),
      );
      await h.pumpPage(tester);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await _tapText(tester, 'Targets');

      expect(find.widgetWithText(TextFormField, '1800'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextFormField, '1800'), '');
      await _tapText(tester, 'Save targets');
      expect(h.nutrition.targets.calories, isNull);
      expect(h.nutrition.targets.proteinG, 50);
    });
  });

  group('logging meals', () {
    testWidgets('manual entry with only calories keeps the rest unknown', (
      tester,
    ) async {
      final h = _Harness();
      await h.pumpPage(tester);

      await _openLogSheet(tester);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Dinner'));
      await tester.pump();
      await tester.enterText(_field('Food name'), 'Test dinner');
      await tester.enterText(_field('Calories (kcal)'), '450');
      await _tapText(tester, 'Save meal');

      final e = h.nutrition.entries.single;
      expect(e.name, 'Test dinner');
      expect(e.mealType, MealType.dinner);
      expect(e.nutrients.calories, 450);
      expect(e.nutrients.proteinG, isNull);
      expect(e.nutrients.fibreG, isNull);
      expect(e.origin, EntryOrigin.manual);
      expect(find.text('Test dinner'), findsOneWidget);
      expect(find.text('450'), findsOneWidget);
    });

    testWidgets('manual entry stores quantity and serving unit', (
      tester,
    ) async {
      final h = _Harness();
      await h.pumpPage(tester);
      await _openLogSheet(tester);
      await tester.enterText(_field('Food name'), 'Test soup');
      await tester.enterText(_field('Quantity (optional)'), '1,5');
      await tester.enterText(_field('Serving unit'), 'bowl');
      await tester.enterText(_field('Calories (kcal)'), '90');
      await tester.enterText(_field('Fibre (g)'), '0');
      await _tapText(tester, 'Save meal');

      final e = h.nutrition.entries.single;
      expect(e.quantity, 1.5);
      expect(e.servingLabel, 'bowl');
      expect(e.nutrients.fibreG, 0, reason: 'an explicit zero is kept');
      expect(e.nutrients.proteinG, isNull);
      expect(find.text('1.5 × bowl'), findsOneWidget);
    });

    testWidgets('validation blocks an empty name and bad numbers', (
      tester,
    ) async {
      final h = _Harness();
      await h.pumpPage(tester);
      await _openLogSheet(tester);
      await tester.enterText(_field('Calories (kcal)'), '-5');
      await _tapText(tester, 'Save meal');

      expect(find.text('Enter a name'), findsOneWidget);
      expect(find.textContaining('between 0 and'), findsOneWidget);
      expect(h.nutrition.entries, isEmpty);
    });

    testWidgets('a meal group add button preselects that meal type', (
      tester,
    ) async {
      final h = _Harness();
      await h.pumpPage(tester);
      await tester.tap(find.byTooltip('Add to snacks'));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Food name'), 'Test snack');
      await _tapText(tester, 'Save meal');
      expect(h.nutrition.entries.single.mealType, MealType.snack);
    });

    testWidgets('food search to a scaled entry with a fractional serving', (
      tester,
    ) async {
      final h = _Harness(foods: const [_testFood]);
      await h.pumpPage(tester);

      await _openLogSheet(tester);
      await _tapText(tester, 'Search foods');
      await tester.enterText(find.byType(TextField), 'test');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.textContaining('piece (50 g)'), findsOneWidget);
      expect(find.text('Custom'), findsOneWidget);
      await tester.tap(find.text('Test food'));
      await tester.pumpAndSettle();

      // Defaults to one of its default serving.
      expect(find.text('100 kcal'), findsOneWidget);
      expect(find.text('5 g'), findsOneWidget);
      await tester.enterText(_field('Quantity'), '1.5');
      await tester.pumpAndSettle();
      expect(find.text('150 kcal'), findsOneWidget);
      expect(find.text('7.5 g'), findsOneWidget);
      await _tapText(tester, 'Save meal');

      final e = h.nutrition.entries.single;
      expect(e.foodId, 7);
      expect(e.quantity, 1.5);
      expect(e.servingLabel, 'piece');
      expect(e.servingBaseAmount, 50);
      expect(e.nutrients.calories, 150);
      expect(e.nutrients.proteinG, 7.5);
      expect(e.nutrients.carbsG, isNull);
      expect(e.origin, EntryOrigin.custom);
      expect(find.text('1.5 × piece'), findsOneWidget);
    });

    testWidgets('a custom food can be created from search and used', (
      tester,
    ) async {
      final h = _Harness();
      await h.pumpPage(tester);
      await _openLogSheet(tester);
      await _tapText(tester, 'Search foods');

      expect(find.text('No foods yet'), findsOneWidget);
      await _tapText(tester, 'Custom food');
      await tester.enterText(_field('Food name'), 'My porridge');
      await tester.enterText(_field('Calories (kcal)'), '70');
      await tester.enterText(_field('Protein (g)'), '2');
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Serving name (optional)'),
        'cup',
      );
      await tester.enterText(_field('Size (g)'), '150');
      await _tapText(tester, 'Save food');

      // Back in the meal sheet with the new food selected.
      expect(find.text('My porridge'), findsOneWidget);
      expect(find.textContaining('105 kcal'), findsOneWidget); // 1 cup = 150 g
      expect(h.foodRepo.foods.single.per100.calories, 70);
      expect(h.foodRepo.foods.single.per100.fatG, isNull);
      await _tapText(tester, 'Save meal');
      expect(h.nutrition.entries.single.nutrients.calories, 105);
    });

    testWidgets('a custom food can use values for one serving', (tester) async {
      final h = _Harness();
      await h.pumpPage(tester);
      await _openLogSheet(tester);
      await _tapText(tester, 'Search foods');
      await _tapText(tester, 'Custom food');

      await tester.enterText(_field('Food name'), 'Test bar');
      await _tapText(tester, 'One serving');
      await tester.enterText(_field('Calories (kcal)'), '200');
      await tester.enterText(_field('Serving name'), 'bar');
      await tester.enterText(_field('Size (g)'), '40');
      await _tapText(tester, 'Save food');

      // 200 kcal for 40 g is 500 kcal per 100 g.
      expect(h.foodRepo.foods.single.per100.calories, 500);
      expect(h.foodRepo.foods.single.servings.single.baseAmount, 40);
    });

    testWidgets('a serving-size food needs a serving size', (tester) async {
      final h = _Harness();
      await h.pumpPage(tester);
      await _openLogSheet(tester);
      await _tapText(tester, 'Search foods');
      await _tapText(tester, 'Custom food');
      await tester.enterText(_field('Food name'), 'Test bar');
      await _tapText(tester, 'One serving');
      await tester.enterText(_field('Calories (kcal)'), '200');
      await _tapText(tester, 'Save food');
      expect(find.text('Enter a serving name'), findsOneWidget);
      expect(find.text('Enter the serving size'), findsOneWidget);
      expect(h.foodRepo.foods, isEmpty);
    });

    testWidgets('enter manually from search returns to manual fields', (
      tester,
    ) async {
      final h = _Harness();
      await h.pumpPage(tester);
      await _openLogSheet(tester);
      await _tapText(tester, 'Search foods');
      await _tapText(tester, 'Enter manually');
      expect(_field('Food name'), findsOneWidget);
      expect(h.nutrition.entries, isEmpty);
    });
  });

  group('editing and deleting entries', () {
    testWidgets('edits a manual entry in place', (tester) async {
      final h = _Harness(
        entries: [
          _entry(
            'Test lunch',
            nutrients: const Nutrients(calories: 300, proteinG: 10),
          ),
        ],
      );
      await h.pumpPage(tester);

      await _tapText(tester, 'Test lunch');
      expect(find.text('Edit entry'), findsOneWidget);
      await tester.enterText(_field('Calories (kcal)'), '350');
      await tester.enterText(_field('Protein (g)'), '');
      await _tapText(tester, 'Save changes');

      final e = h.nutrition.entries.single;
      expect(e.nutrients.calories, 350);
      expect(e.nutrients.proteinG, isNull, reason: 'cleared means unknown');
      expect(find.text('350'), findsOneWidget);
    });

    testWidgets('moves an entry to another meal type', (tester) async {
      final h = _Harness(entries: [_entry('Test item', type: MealType.lunch)]);
      await h.pumpPage(tester);
      await _tapText(tester, 'Test item');
      await tester.tap(find.widgetWithText(ChoiceChip, 'Dinner'));
      await tester.pump();
      await _tapText(tester, 'Save changes');
      expect(h.nutrition.entries.single.mealType, MealType.dinner);
    });

    testWidgets('deletes an entry after confirming', (tester) async {
      final h = _Harness(entries: [_entry('Test lunch')]);
      await h.pumpPage(tester);
      await _tapText(tester, 'Test lunch');
      await _tapText(tester, 'Delete entry');
      expect(find.text('Delete entry?'), findsOneWidget);
      await _tapText(tester, 'Delete');
      expect(h.nutrition.entries, isEmpty);
      expect(find.text('Test lunch'), findsNothing);
    });

    testWidgets('cancelling the confirmation keeps the entry', (tester) async {
      final h = _Harness(entries: [_entry('Test lunch')]);
      await h.pumpPage(tester);
      await _tapText(tester, 'Test lunch');
      await _tapText(tester, 'Delete entry');
      await _tapText(tester, 'Cancel');
      expect(h.nutrition.entries, hasLength(1));
    });

    testWidgets(
      'a food entry is rescaled from its saved values, not the current food',
      (tester) async {
        // The entry was logged as 1 x 50 g = 100 kcal. The food has since been
        // changed to 999 kcal per 100 g.
        final h = _Harness(
          foods: const [
            Food(
              id: 7,
              name: 'Test food',
              per100: Nutrients(calories: 999, proteinG: 99),
              servings: [
                FoodServing(
                  id: 70,
                  label: 'piece',
                  baseAmount: 50,
                  isDefault: true,
                ),
              ],
            ),
          ],
          entries: [
            _entry(
              'Test food',
              nutrients: const Nutrients(calories: 100, proteinG: 5),
              foodId: 7,
              quantity: 1,
              servingLabel: 'piece',
              servingBaseAmount: 50,
              origin: EntryOrigin.custom,
            ),
          ],
        );
        await h.pumpPage(tester);

        await _tapText(tester, 'Test food');
        expect(find.text('100 kcal'), findsWidgets);
        await tester.enterText(_field('Quantity'), '3');
        await tester.pumpAndSettle();
        expect(find.text('300 kcal'), findsOneWidget);
        expect(find.text('15 g'), findsOneWidget);
        await _tapText(tester, 'Save changes');

        final e = h.nutrition.entries.single;
        expect(e.nutrients.calories, 300);
        expect(e.nutrients.proteinG, 15);
        expect(e.nutrients.carbsG, isNull);
        expect(e.quantity, 3);
        expect(e.foodId, 7);
      },
    );

    testWidgets('an entry whose food was deleted can still be edited', (
      tester,
    ) async {
      final h = _Harness(
        entries: [
          _entry(
            'Gone food',
            nutrients: const Nutrients(calories: 100),
            foodId: 99,
            quantity: 1,
            servingLabel: 'piece',
            servingBaseAmount: 50,
            origin: EntryOrigin.dataset,
            sourceName: 'Test Databank',
          ),
        ],
      );
      await h.pumpPage(tester);
      expect(find.text('Test Databank'), findsOneWidget);

      await _tapText(tester, 'Gone food');
      await tester.enterText(_field('Quantity'), '2');
      await tester.pumpAndSettle();
      await _tapText(tester, 'Save changes');

      final e = h.nutrition.entries.single;
      expect(e.nutrients.calories, 200);
      expect(e.sourceName, 'Test Databank');
      expect(e.origin, EntryOrigin.dataset);
    });
  });

  group('history and previous days', () {
    final yesterday = DateTime(2025, 1, 14, 12);

    testWidgets('previous and next day buttons move between days', (
      tester,
    ) async {
      await _Harness(
        entries: [
          _entry('Today item'),
          _entry('Yesterday item', at: yesterday),
        ],
      ).pumpPage(tester);

      expect(find.text('Today item'), findsOneWidget);
      expect(find.text('Yesterday item'), findsNothing);
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.chevron_right),
            )
            .onPressed,
        isNull,
        reason: 'cannot go past today',
      );

      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();
      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.text('Yesterday item'), findsOneWidget);
      expect(find.text('Today item'), findsNothing);

      await tester.tap(find.byTooltip('Next day'));
      await tester.pumpAndSettle();
      expect(find.text('Today item'), findsOneWidget);
    });

    testWidgets('history lists days with totals and opens a day', (
      tester,
    ) async {
      await _Harness(
        entries: [
          _entry('Today item', nutrients: const Nutrients(calories: 300)),
          _entry(
            'Yesterday item',
            at: yesterday,
            nutrients: const Nutrients(calories: 800, proteinG: 40),
          ),
        ],
      ).pumpPage(tester);

      await _tapText(tester, 'History');
      expect(find.text('300 kcal'), findsOneWidget);
      expect(find.text('800 kcal'), findsOneWidget);
      expect(find.textContaining('1 entry'), findsNWidgets(2));

      await tester.tap(find.textContaining('Yesterday ·'));
      await tester.pumpAndSettle();
      expect(find.text('Yesterday item'), findsOneWidget);
      expect(find.text('800'), findsOneWidget);
    });

    testWidgets('history has an empty state', (tester) async {
      await _Harness().pumpPage(tester);
      await _tapText(tester, 'History');
      expect(
        find.textContaining('No meals logged in the last'),
        findsOneWidget,
      );
    });

    testWidgets('a past day can be edited and logged into', (tester) async {
      final h = _Harness(entries: [_entry('Yesterday item', at: yesterday)]);
      await h.pumpPage(tester);
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();

      await _openLogSheet(tester);
      await tester.enterText(_field('Food name'), 'Late entry');
      await _tapText(tester, 'Save meal');

      final added = h.nutrition.entries.firstWhere(
        (e) => e.name == 'Late entry',
      );
      expect(added.day, DateTime(2025, 1, 14));
    });
  });

  group('food library and import', () {
    Future<void> openLibrary(WidgetTester tester) async {
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await _tapText(tester, 'Food library');
    }

    testWidgets('starts empty and says so', (tester) async {
      await _Harness().pumpPage(tester);
      await openLibrary(tester);
      expect(find.textContaining('No datasets imported'), findsOneWidget);
      expect(
        find.textContaining('Foods you create appear here'),
        findsOneWidget,
      );
    });

    testWidgets('edits and deletes a custom food', (tester) async {
      final h = _Harness(foods: const [_testFood]);
      await h.pumpPage(tester);
      await openLibrary(tester);

      await _tapText(tester, 'Test food');
      expect(find.text('Edit food'), findsOneWidget);
      await tester.enterText(_field('Food name'), 'Renamed food');
      await _tapText(tester, 'Save changes');
      expect(h.foodRepo.foods.single.name, 'Renamed food');
      expect(h.foodRepo.foods.single.servings.single.label, 'piece');

      await _tapText(tester, 'Renamed food');
      await _tapText(tester, 'Delete food');
      await _tapText(tester, 'Delete');
      expect(h.foodRepo.foods, isEmpty);
    });

    testWidgets('imports a CSV with its source details', (tester) async {
      final h = _Harness(
        file: const PickedTextFile(
          name: 'test_foods.csv',
          content:
              'name,calories_per_100,protein_per_100,source_ref\n'
              'Test A,100,5,A1\n'
              'Test B,200,,B1\n'
              'Bad row,,1,C1\n',
        ),
      );
      await h.pumpPage(tester);
      await openLibrary(tester);
      await _tapText(tester, 'Import food file');
      await _tapText(tester, 'Choose file');

      expect(find.text('2 foods ready to import'), findsOneWidget);
      expect(find.text('1 rows skipped'), findsOneWidget);
      expect(find.textContaining('Row 4'), findsOneWidget);

      await tester.enterText(_field('Dataset name'), 'Test Databank');
      await tester.enterText(_field('Version or year (optional)'), '2024');
      await tester.enterText(
        _field('Licence or permission (recommended)'),
        'CC0 (test)',
      );
      await tester.ensureVisible(find.text('Import 2 foods'));
      await _tapText(tester, 'Import 2 foods');

      expect(find.text('Import complete'), findsOneWidget);
      expect(find.text('2 added, 0 updated.'), findsOneWidget);
      final (info, foods) = h.foodRepo.imports.single;
      expect(info.name, 'Test Databank');
      expect(info.version, '2024');
      expect(info.licence, 'CC0 (test)');
      expect(foods.map((f) => f.name), ['Test A', 'Test B']);
      expect(foods.last.per100.proteinG, isNull);

      await _tapText(tester, 'Done');
      expect(
        find.textContaining('2 foods · Licence: CC0 (test)'),
        findsOneWidget,
      );
    });

    testWidgets(
      'a file that cannot be read shows an error and imports nothing',
      (tester) async {
        final h = _Harness(
          file: const PickedTextFile(
            name: 'bad.csv',
            content: 'foo,bar\n1,2\n',
          ),
        );
        await h.pumpPage(tester);
        await openLibrary(tester);
        await _tapText(tester, 'Import food file');
        await _tapText(tester, 'Choose file');
        expect(find.textContaining('header row must include'), findsOneWidget);
        expect(
          find.byType(FilledButton),
          findsNothing,
          reason: 'nothing to import',
        );
        expect(h.foodRepo.imports, isEmpty);
      },
    );

    testWidgets('cancelling the file picker changes nothing', (tester) async {
      final h = _Harness();
      await h.pumpPage(tester);
      await openLibrary(tester);
      await _tapText(tester, 'Import food file');
      await _tapText(tester, 'Choose file');
      expect(find.text('Choose file'), findsOneWidget);
      expect(h.foodRepo.imports, isEmpty);
    });

    testWidgets('imported foods are searchable and show their source', (
      tester,
    ) async {
      final h = _Harness(
        foods: const [
          Food(
            id: 50,
            name: 'Test dosa',
            per100: Nutrients(calories: 160),
            datasetId: 1,
            datasetName: 'Test Databank',
            sourceRef: 'D1',
            servings: [
              FoodServing(
                id: 500,
                label: 'dosa',
                baseAmount: 90,
                origin: ServingOrigin.derived,
              ),
            ],
          ),
        ],
      );
      await h.pumpPage(tester);
      await _openLogSheet(tester);
      await _tapText(tester, 'Search foods');
      await tester.enterText(find.byType(TextField), 'dosa');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('Test Databank'), findsOneWidget);
      expect(find.textContaining('dosa (≈90 g)'), findsOneWidget);

      await tester.tap(find.text('Test dosa'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Source: Test Databank · code D1'),
        findsOneWidget,
      );
      expect(
        find.textContaining('≈ means the serving weight was calculated'),
        findsOneWidget,
      );
      await _tapText(tester, 'Save meal');

      final e = h.nutrition.entries.single;
      expect(e.origin, EntryOrigin.dataset);
      expect(e.sourceName, 'Test Databank');
      expect(e.sourceRef, 'D1');
      expect(e.nutrients.calories, 144); // 90 g at 160 kcal per 100 g
    });
  });

  group('integration and themes', () {
    testWidgets('quick action Log meal opens the meal sheet', (tester) async {
      final h = _Harness();
      await h.pumpApp(tester);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Log meal'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Search foods'), findsOneWidget);
      await tester.enterText(_field('Food name'), 'Quick meal');
      await tester.enterText(_field('Calories (kcal)'), '120');
      await _tapText(tester, 'Save meal');
      expect(h.nutrition.entries.single.name, 'Quick meal');
    });

    testWidgets('the dashboard nutrition card opens the page', (tester) async {
      await _Harness().pumpApp(tester);
      await tester.tap(find.text('Log food'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing logged.'), findsNWidgets(4));
    });

    testWidgets('fits a narrow phone with large text', (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);

      final h = _Harness(
        entries: [
          _entry(
            'Test meal with a rather long descriptive name for wrapping',
            nutrients: const Nutrients(
              calories: 1234,
              proteinG: 45.5,
              carbsG: 150,
              fatG: 40,
              fibreG: 12,
            ),
            quantity: 1.5,
            servingLabel: 'a long serving unit name',
            servingBaseAmount: 120,
            origin: EntryOrigin.dataset,
            sourceName: 'Test Databank 2024',
          ),
        ],
        foods: const [_testFood],
        targets: const NutritionTargetValues(
          calories: 2000,
          proteinG: 60,
          carbsG: 250,
          fatG: 70,
          fibreG: 30,
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: h._overrides,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const NutritionPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final entry = find.text(
        'Test meal with a rather long descriptive name for wrapping',
      );
      await tester.ensureVisible(entry);
      await tester.pumpAndSettle();
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Edit entry'), findsOneWidget);
    });

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('every view renders without errors in $mode', (tester) async {
        final h = _Harness(
          entries: [
            _entry(
              'Test meal',
              nutrients: const Nutrients(calories: 500, proteinG: 20),
            ),
            _entry('Old', at: DateTime(2025, 1, 10, 12)),
          ],
          foods: const [_testFood],
          targets: const NutritionTargetValues(calories: 2000, proteinG: 60),
        );
        await h.pumpPage(tester, mode: mode);
        await _tapText(tester, 'History');
        await _tapText(tester, 'Day');
        await _openLogSheet(tester);
        await _tapText(tester, 'Search foods');
        await tester.enterText(find.byType(TextField), 'test');
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });
}
