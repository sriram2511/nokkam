import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nokkam/data/database/app_database.dart';
import 'package:nokkam/data/repositories/drift_discipline_repositories.dart';
import 'package:nokkam/data/repositories/drift_insights_repository.dart';
import 'package:nokkam/data/repositories/drift_learning_repositories.dart';
import 'package:nokkam/data/repositories/drift_nutrition_repositories.dart';
import 'package:nokkam/data/repositories/drift_repositories.dart';
import 'package:nokkam/data/repositories/drift_usage_repository.dart';
import 'package:nokkam/domain/models/book.dart';
import 'package:nokkam/domain/models/health_metric.dart';
import 'package:nokkam/domain/models/insights_range.dart';
import 'package:nokkam/domain/models/meal.dart';
import 'package:nokkam/domain/models/nutrients.dart';
import 'package:nokkam/domain/models/screen_time.dart';
import 'package:nokkam/domain/models/usage_history.dart';
import 'package:nokkam/domain/models/workout.dart';
import 'package:nokkam/domain/services/insights_engine.dart';

// Made-up fixtures against an in-memory database. "Today" is Wednesday
// 15 January 2025, and the span read is 2 to 15 January.
final _today = DateTime(2025, 1, 15);
DateTime _d(int day, [int month = 1, int year = 2025]) =>
    DateTime(year, month, day);
final _span = DatePeriod(_d(2), _d(15));

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late DriftHealthRepository health;
  late DriftHabitRepository habits;
  late DriftNutritionRepository nutrition;
  late DriftWorkoutRepository workouts;
  late DriftBookRepository books;
  late DriftReadingSessionRepository sessions;
  late DriftReadingGoalRepository readingGoals;
  late DriftPersonalGoalRepository goals;
  late DriftUsageHistoryRepository usage;
  late DriftInsightsRepository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    health = DriftHealthRepository(db);
    habits = DriftHabitRepository(db);
    nutrition = DriftNutritionRepository(db);
    workouts = DriftWorkoutRepository(db);
    books = DriftBookRepository(db);
    sessions = DriftReadingSessionRepository(db);
    readingGoals = DriftReadingGoalRepository(db);
    goals = DriftPersonalGoalRepository(db);
    usage = DriftUsageHistoryRepository(db);
    repo = DriftInsightsRepository(
      db,
      health: health,
      habits: habits,
      readingGoals: readingGoals,
      usage: usage,
    );
  });
  tearDown(() => db.close());

  Future<int> meal(DateTime at, {double? kcal, String name = 'Test meal'}) =>
      nutrition.addEntry(
        MealEntryDraft(
          name: name,
          mealType: MealType.other,
          loggedAt: at,
          nutrients: Nutrients(calories: kcal),
        ),
      );

  group('empty database', () {
    test('every list is empty and goals are unset', () async {
      final data = await repo.load(_span);
      expect(data.steps, isEmpty);
      expect(data.sleepMinutes, isEmpty);
      expect(data.weight, isEmpty);
      expect(data.weightUnit, WeightUnit.kg);
      expect(data.workouts, isEmpty);
      expect(data.meals, isEmpty);
      expect(data.calorieTargets, isEmpty);
      expect(data.reading, isEmpty);
      expect(data.readingDailyGoal, isNull);
      expect(data.booksCompleted, isEmpty);
      expect(data.milestonesCompleted, isEmpty);
      expect(data.screenTimeMinutes, isEmpty);
      expect(data.screenTimeStart, isNull);
      expect(data.screenTimeDailyTargetMinutes, isNull);
      expect(data.habits, isEmpty);
      expect(data.habitCompletions, isEmpty);
    });

    test('the engine reports it as no data', () async {
      final report = InsightsEngine.build(
        data: await repo.load(_span),
        range: InsightsRange.week(_today),
        today: _today,
      );
      expect(report.hasAnyData, isFalse);
    });
  });

  group('health', () {
    test('one value per day, imported beats manual', () async {
      await health.addMetric(
        type: HealthMetricType.steps,
        value: 6000,
        unit: 'steps',
        measuredAt: DateTime(2025, 1, 10, 20),
      );
      await health.addMetric(
        type: HealthMetricType.steps,
        value: 9000,
        unit: 'steps',
        measuredAt: DateTime(2025, 1, 10, 21),
        source: MetricSource.healthConnect,
        externalId: 'a',
      );
      await health.addMetric(
        type: HealthMetricType.steps,
        value: 4000,
        unit: 'steps',
        measuredAt: DateTime(2025, 1, 11, 20),
      );
      final data = await repo.load(_span);
      expect(data.steps.map((v) => v.day), [_d(10), _d(11)]);
      expect(data.steps.map((v) => v.value), [9000, 4000]);
    });

    test('sleep is read separately from steps', () async {
      await health.addMetric(
        type: HealthMetricType.sleepMinutes,
        value: 450,
        unit: 'min',
        measuredAt: DateTime(2025, 1, 12, 7),
      );
      final data = await repo.load(_span);
      expect(data.sleepMinutes.single.value, 450);
      expect(data.steps, isEmpty);
    });

    test('weight follows the unit of the latest record', () async {
      await health.addMetric(
        type: HealthMetricType.weight,
        value: 165,
        unit: 'lb',
        measuredAt: DateTime(2025, 1, 5, 8),
      );
      await health.addMetric(
        type: HealthMetricType.weight,
        value: 74,
        unit: 'kg',
        measuredAt: DateTime(2025, 1, 12, 8),
      );
      final data = await repo.load(_span);
      expect(data.weightUnit, WeightUnit.kg);
      expect(data.weight.first.value, closeTo(165 / 2.2046226218, 1e-6));
      expect(data.weight.last.value, 74);
    });

    test('records outside the span are not read', () async {
      await health.addMetric(
        type: HealthMetricType.steps,
        value: 1,
        unit: 'steps',
        measuredAt: DateTime(2025, 1, 1, 23, 59),
      );
      await health.addMetric(
        type: HealthMetricType.steps,
        value: 2,
        unit: 'steps',
        measuredAt: DateTime(2025, 1, 16, 0, 1),
      );
      expect((await repo.load(_span)).steps, isEmpty);
    });
  });

  group('meals', () {
    test('grouped by local day, with a count and a calorie sum', () async {
      await meal(DateTime(2025, 1, 10, 8), kcal: 400);
      await meal(DateTime(2025, 1, 10, 13), kcal: 700);
      await meal(DateTime(2025, 1, 11, 9), kcal: 300);
      final data = await repo.load(_span);
      expect(data.meals.map((m) => m.day), [_d(10), _d(11)]);
      expect(data.meals.map((m) => m.meals), [2, 1]);
      expect(data.meals.map((m) => m.calories), [1100, 300]);
    });

    test('a meal just before midnight stays on its own day', () async {
      await meal(DateTime(2025, 1, 10, 23, 45), kcal: 100);
      await meal(DateTime(2025, 1, 11, 0, 15), kcal: 200);
      final data = await repo.load(_span);
      expect(data.meals.map((m) => m.day), [_d(10), _d(11)]);
      expect(data.meals.map((m) => m.calories), [100, 200]);
    });

    test('unknown calories stay null, and are not summed as zero', () async {
      await meal(DateTime(2025, 1, 10, 8));
      await meal(DateTime(2025, 1, 11, 8), kcal: 500);
      await meal(DateTime(2025, 1, 11, 12));
      final data = await repo.load(_span);
      expect(data.meals.first.calories, isNull);
      expect(data.meals.first.meals, 1);
      expect(data.meals.last.calories, 500);
      expect(data.meals.last.meals, 2);
    });

    test('meals outside the span are not read', () async {
      await meal(DateTime(2025, 1, 1, 23, 59), kcal: 1);
      await meal(DateTime(2025, 1, 16, 0, 0), kcal: 1);
      await meal(DateTime(2025, 1, 15, 23, 59), kcal: 1);
      expect((await repo.load(_span)).meals.map((m) => m.day), [_d(15)]);
    });

    test('targets come back oldest first, with cleared ones as null', () async {
      await nutrition.saveTargets(
        const NutritionTargetValues(calories: 2000),
        effectiveFrom: _d(1),
      );
      await nutrition.saveTargets(
        const NutritionTargetValues(),
        effectiveFrom: _d(10),
      );
      await nutrition.saveTargets(
        const NutritionTargetValues(calories: 1800),
        effectiveFrom: _d(20),
      );
      final targets = (await repo.load(_span)).calorieTargets;
      expect(targets.map((t) => t.effectiveFrom), [_d(1), _d(10)]);
      expect(targets.map((t) => t.calories), [2000, null]);
    });
  });

  group('workouts', () {
    test('grouped by day with minutes', () async {
      await workouts.addWorkout(
        type: WorkoutType.run,
        durationMinutes: 30,
        startedAt: DateTime(2025, 1, 10, 7),
      );
      await workouts.addWorkout(
        type: WorkoutType.walk,
        durationMinutes: 20,
        startedAt: DateTime(2025, 1, 10, 18),
      );
      await workouts.addWorkout(
        type: WorkoutType.run,
        durationMinutes: 45,
        startedAt: DateTime(2025, 1, 12, 7),
      );
      final data = await repo.load(_span);
      expect(data.workouts.map((w) => w.day), [_d(10), _d(12)]);
      expect(data.workouts.map((w) => w.count), [2, 1]);
      expect(data.workouts.map((w) => w.minutes), [50, 45]);
    });
  });

  group('reading', () {
    Future<int> book(
      String title, {
      BookStatus status = BookStatus.reading,
      DateTime? done,
    }) async {
      final result = await books.addBook(
        BookDraft(
          title: title,
          totalPages: 500,
          status: status,
          completedDate: done,
        ),
      );
      return result.id!;
    }

    test('pages and sessions per day, across books', () async {
      final a = await book('Book A');
      final b = await book('Book B');
      await sessions.logSession(
        a,
        ReadingSessionDraft(
          date: _d(10),
          startPage: 0,
          endPage: 20,
          durationMinutes: 30,
        ),
      );
      await sessions.logSession(
        b,
        ReadingSessionDraft(date: _d(10), startPage: 0, endPage: 15),
      );
      await sessions.logSession(
        a,
        ReadingSessionDraft(date: _d(12), startPage: 20, endPage: 25),
      );
      final data = await repo.load(_span);
      expect(data.reading.map((r) => r.day), [_d(10), _d(12)]);
      expect(data.reading.map((r) => r.pages), [35, 5]);
      expect(data.reading.map((r) => r.sessions), [2, 1]);
      expect(data.reading.first.minutes, 30);
      expect(data.reading.last.minutes, isNull);
    });

    test('the daily goal is read', () async {
      await readingGoals.saveGoals(const ReadingGoals(dailyPages: 20));
      expect((await repo.load(_span)).readingDailyGoal, 20);
    });

    test('books completed in the span, completed status only', () async {
      await book('Done in span', status: BookStatus.completed, done: _d(10));
      await book('Done before', status: BookStatus.completed, done: _d(1));
      await book('Done after', status: BookStatus.completed, done: _d(16));
      await book('Still reading');
      final data = await repo.load(_span);
      expect(data.booksCompleted.map((b) => b.title), ['Done in span']);
      expect(data.booksCompleted.single.date, _d(10));
    });
  });

  group('habits', () {
    test('listed habits only, completions limited to the span', () async {
      final read = await habits.addHabit(
        name: 'Read',
        startDate: _d(1, 12, 2024),
      );
      final paused = await habits.addHabit(
        name: 'Paused',
        startDate: _d(1, 12, 2024),
      );
      final archived = await habits.addHabit(
        name: 'Archived',
        startDate: _d(1, 12, 2024),
      );
      await habits.setActive(paused, active: false);
      await habits.archiveHabit(archived);
      for (final d in [_d(1), _d(5), _d(9), _d(16)]) {
        await habits.setCompleted(read, d, completed: true);
      }
      await habits.setCompleted(paused, _d(5), completed: true);

      final data = await repo.load(_span);
      expect(data.habits.map((h) => h.name), ['Read']);
      expect(data.habitCompletions[read], {_d(5), _d(9)});
      expect(data.habitCompletions.containsKey(archived), isFalse);
    });
  });

  group('screen time', () {
    UsageDay day(int d, List<int> minutes) => UsageDay(
      day: _d(d),
      source: UsageSnapshotSource.android,
      apps: [
        for (var i = 0; i < minutes.length; i++)
          AppUsage(
            packageName: 'app$i',
            label: 'App $i',
            foreground: Duration(minutes: minutes[i]),
          ),
      ],
    );

    test('sums every app into minutes per day', () async {
      await usage.saveDay(day(10, [60, 30, 15]));
      await usage.saveDay(day(11, [45]));
      await usage.saveDay(day(1, [999]));
      final data = await repo.load(_span);
      expect(data.screenTimeMinutes.map((v) => v.day), [_d(10), _d(11)]);
      expect(data.screenTimeMinutes.map((v) => v.value), [105, 45]);
    });

    test('a day that was never stored is absent, not zero', () async {
      await usage.saveDay(day(10, [60]));
      await usage.saveDay(day(12, [60]));
      final data = await repo.load(_span);
      expect(data.screenTimeMinutes.map((v) => v.day), [_d(10), _d(12)]);
    });

    test('history start and the daily total target', () async {
      await usage.saveDay(day(8, [60]));
      await usage.saveDay(day(10, [60]));
      await usage.saveGoal(const UsageGoal(target: Duration(minutes: 150)));
      await usage.saveGoal(
        const UsageGoal(
          packageName: 'app0',
          appLabel: 'App 0',
          target: Duration(minutes: 20),
        ),
      );
      final data = await repo.load(_span);
      expect(data.screenTimeStart, _d(8));
      expect(data.screenTimeDailyTargetMinutes, 150);
    });

    test('an app-only target is not the daily target', () async {
      await usage.saveGoal(
        const UsageGoal(
          packageName: 'app0',
          appLabel: 'App 0',
          target: Duration(minutes: 20),
        ),
      );
      expect((await repo.load(_span)).screenTimeDailyTargetMinutes, isNull);
    });
  });

  group('goal milestones', () {
    Future<void> milestone(int goalId, String title, {DateTime? completedAt}) =>
        db
            .into(db.goalMilestones)
            .insert(
              GoalMilestonesCompanion.insert(
                goalId: goalId,
                title: title,
                sortOrder: 0,
                isCompleted: Value(completedAt != null),
                completedAt: Value(completedAt),
              ),
            );

    test('completed in the span, for goals that are not archived', () async {
      final live = await goals.addGoal(title: 'Live goal');
      final gone = await goals.addGoal(title: 'Archived goal');
      await milestone(live, 'In span', completedAt: DateTime(2025, 1, 11, 22));
      await milestone(live, 'Before', completedAt: DateTime(2025, 1, 1, 22));
      await milestone(live, 'After', completedAt: DateTime(2025, 1, 16, 1));
      await milestone(live, 'Open');
      await milestone(gone, 'Hidden', completedAt: DateTime(2025, 1, 11, 22));
      await goals.archiveGoal(gone);

      final data = await repo.load(_span);
      expect(data.milestonesCompleted, hasLength(1));
      final m = data.milestonesCompleted.single;
      expect(m.title, 'In span');
      expect(m.goalTitle, 'Live goal');
      expect(m.date, _d(11));
    });
  });

  group('end to end', () {
    test('the engine builds a report from stored rows', () async {
      for (final d in [10, 11, 12, 13]) {
        await health.addMetric(
          type: HealthMetricType.sleepMinutes,
          value: 420,
          unit: 'min',
          measuredAt: DateTime(2025, 1, d, 7),
        );
        await meal(DateTime(2025, 1, d, 12), kcal: 2000);
      }
      await nutrition.saveTargets(
        const NutritionTargetValues(calories: 2000),
        effectiveFrom: _d(1),
      );
      final data = await repo.load(InsightsRange.week(_today).span);
      final report = InsightsEngine.build(
        data: data,
        range: InsightsRange.week(_today),
        today: _today,
      );
      expect(report.hasAnyData, isTrue);
      expect(report.sleep.current!.value, 420);
      expect(report.calories.current!.value, 2000);
      expect(report.calorieAdherence.current!.value, 100);
      expect(report.nutritionLogging.current!.days, 4);
      expect(report.steps.current, isNull);
    });
  });
}
