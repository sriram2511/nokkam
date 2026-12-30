import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nokkam/data/database/app_database.dart';
import 'package:nokkam/data/repositories/drift_discipline_repositories.dart';
import 'package:nokkam/data/repositories/drift_nutrition_repositories.dart';
import 'package:nokkam/data/repositories/drift_repositories.dart';
import 'package:nokkam/domain/models/app_theme_mode.dart';
import 'package:nokkam/domain/models/health_metric.dart';
import 'package:nokkam/domain/models/priority.dart';

void main() {
  late AppDatabase db;
  final monday = DateTime(2025, 1, 13);
  final tuesday = DateTime(2025, 1, 14);

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  group('habits', () {
    test('completion is per day and can be undone', () async {
      final repo = DriftHabitRepository(db);
      final id = await repo.addHabit(name: ' Read ', startDate: monday);

      var entries = await repo.watchEntriesForDay(monday).first;
      expect(entries.single.habit.name, 'Read');
      expect(entries.single.completed, isFalse);

      await repo.setCompleted(id, monday, completed: true);
      await repo.setCompleted(id, monday, completed: true); // idempotent
      entries = await repo.watchEntriesForDay(monday).first;
      expect(entries.single.completed, isTrue);

      // A different day is unaffected.
      entries = await repo.watchEntriesForDay(tuesday).first;
      expect(entries.single.completed, isFalse);

      await repo.setCompleted(id, monday, completed: false);
      entries = await repo.watchEntriesForDay(monday).first;
      expect(entries.single.completed, isFalse);
    });

    test('archived habits leave the list but keep history', () async {
      final repo = DriftHabitRepository(db);
      final id = await repo.addHabit(name: 'Run', startDate: monday);
      await repo.setCompleted(id, monday, completed: true);
      await repo.archiveHabit(id);

      expect(await repo.watchEntriesForDay(monday).first, isEmpty);
      expect(await db.select(db.habitCompletions).get(), hasLength(1));
    });

    test('updates name and clears a blank description', () async {
      final repo = DriftHabitRepository(db);
      final id = await repo.addHabit(
        name: 'Run',
        description: 'Morning',
        startDate: monday,
      );
      await repo.updateHabit(id, name: 'Jog', description: '  ');
      final habit = (await repo.watchEntriesForDay(monday).first).single.habit;
      expect(habit.name, 'Jog');
      expect(habit.description, isNull);
    });
  });

  group('priorities', () {
    test('are scoped to their day and toggle completion', () async {
      final repo = DriftPriorityRepository(db);
      final id = await repo.addPriority(
        title: 'Ship it',
        category: PriorityCategory.work,
        day: monday,
      );

      expect(await repo.watchForDay(tuesday).first, isEmpty);
      var items = await repo.watchForDay(monday).first;
      expect(items.single.category, PriorityCategory.work);
      expect(items.single.isCompleted, isFalse);

      await repo.setCompleted(id, completed: true);
      items = await repo.watchForDay(monday).first;
      expect(items.single.isCompleted, isTrue);

      await repo.setCompleted(id, completed: false);
      items = await repo.watchForDay(monday).first;
      expect(items.single.isCompleted, isFalse);
    });

    test('can be edited and deleted', () async {
      final repo = DriftPriorityRepository(db);
      final id = await repo.addPriority(
        title: 'A',
        category: PriorityCategory.other,
        day: monday,
      );
      await repo.updatePriority(
        id,
        title: 'B',
        category: PriorityCategory.health,
        day: monday,
      );
      final item = (await repo.watchForDay(monday).first).single;
      expect(item.title, 'B');
      expect(item.category, PriorityCategory.health);

      await repo.deletePriority(id);
      expect(await repo.watchForDay(monday).first, isEmpty);
    });
  });

  group('health metrics', () {
    test('latest weight follows measurement date and survives edits', () async {
      final repo = DriftHealthRepository(db);
      expect(await repo.watchLatest(HealthMetricType.weight).first, isNull);

      await repo.addMetric(
        type: HealthMetricType.weight,
        value: 80,
        unit: 'kg',
        measuredAt: DateTime(2025, 1, 10, 8),
      );
      final newest = await repo.addMetric(
        type: HealthMetricType.weight,
        value: 79,
        unit: 'kg',
        measuredAt: DateTime(2025, 1, 12, 8),
      );

      var latest = await repo.watchLatest(HealthMetricType.weight).first;
      expect(latest!.value, 79);
      expect(latest.measuredAt, DateTime(2025, 1, 12, 8));

      // Correct a typo.
      await repo.updateMetric(
        newest,
        value: 79.5,
        unit: 'kg',
        measuredAt: DateTime(2025, 1, 12, 8),
      );
      latest = await repo.watchLatest(HealthMetricType.weight).first;
      expect(latest!.value, 79.5);

      // Deleting the newest falls back to the previous entry.
      await repo.deleteMetric(newest);
      latest = await repo.watchLatest(HealthMetricType.weight).first;
      expect(latest!.value, 80);
    });

    test('metric types are kept separate', () async {
      final repo = DriftHealthRepository(db);
      await repo.addMetric(
        type: HealthMetricType.steps,
        value: 5000,
        unit: 'steps',
        measuredAt: DateTime(2025, 1, 12),
      );
      expect(await repo.watchLatest(HealthMetricType.weight).first, isNull);
      expect(
        (await repo.watchLatest(HealthMetricType.steps).first)!.value,
        5000,
      );
    });
  });

  group('nutrition', () {
    test('is empty without meals and ignores other days', () async {
      final repo = DriftNutritionRepository(db);
      var s = await repo.watchDailySummary(monday).first;
      expect(s.hasMeals, isFalse);
      expect(s.hasTarget, isFalse);

      await db
          .into(db.meals)
          .insert(
            MealsCompanion.insert(
              name: 'Yesterday lunch',
              loggedAt: DateTime(2025, 1, 12, 13),
              calories: const Value(700),
            ),
          );
      s = await repo.watchDailySummary(monday).first;
      expect(s.hasMeals, isFalse);
    });

    test('sums the day and applies the latest target', () async {
      final repo = DriftNutritionRepository(db);
      Future<void> meal(String n, DateTime at, double kcal, double p) => db
          .into(db.meals)
          .insert(
            MealsCompanion.insert(
              name: n,
              loggedAt: at,
              calories: Value(kcal),
              proteinG: Value(p),
              fibreG: const Value(5),
            ),
          )
          .then((_) {});

      await meal('Breakfast', DateTime(2025, 1, 13, 8), 400, 20);
      await meal('Dinner', DateTime(2025, 1, 13, 23, 30), 600, 35);
      await meal('Next day', DateTime(2025, 1, 14, 0, 5), 999, 99);

      await db
          .into(db.nutritionTargets)
          .insert(
            NutritionTargetsCompanion.insert(
              effectiveFrom: '2025-01-01',
              calories: const Value(1800),
            ),
          );
      await db
          .into(db.nutritionTargets)
          .insert(
            NutritionTargetsCompanion.insert(
              effectiveFrom: '2025-01-10',
              calories: const Value(2000),
            ),
          );

      final s = await repo.watchDailySummary(monday).first;
      expect(s.mealCount, 2);
      expect(s.calories, 1000);
      expect(s.proteinG, 55);
      expect(s.fibreG, 10);
      expect(s.targetCalories, 2000);
      expect(s.remainingCalories, 1000);
    });
  });

  test('theme mode defaults to system and persists', () async {
    final repo = DriftSettingsRepository(db);
    expect(await repo.watchThemeMode().first, AppThemeMode.system);
    await repo.setThemeMode(AppThemeMode.dark);
    await repo.setThemeMode(AppThemeMode.light);
    expect(await repo.watchThemeMode().first, AppThemeMode.light);
  });
}
