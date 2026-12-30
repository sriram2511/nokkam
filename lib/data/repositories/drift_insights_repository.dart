import 'package:drift/drift.dart';

import '../../core/utils/date_utils.dart';
import '../../domain/models/book.dart';
import '../../domain/models/health_metric.dart';
import '../../domain/models/insights.dart';
import '../../domain/models/insights_range.dart';
import '../../domain/repositories/repositories.dart';
import '../../domain/services/daily_aggregator.dart';
import '../database/app_database.dart';
import 'drift_repositories.dart';

/// Reads the figures Insights needs.
///
/// Tables that grow fast (meals, reading sessions, usage, workouts, habit
/// completions) are grouped by day in SQL, so a year costs a few hundred rows
/// instead of every record. Health metrics hold at most a handful of records a
/// day and need the shared "which record wins" rule, so they go through
/// [HealthRepository] and [DailyAggregator], the same path as the Health page.
class DriftInsightsRepository implements InsightsRepository {
  DriftInsightsRepository(
    this._db, {
    required this._health,
    required this._habits,
    required this._readingGoals,
    required this._usage,
    SettingsRepository? settings,
  }) : _settings = settings ?? DriftSettingsRepository(_db);

  final AppDatabase _db;
  final HealthRepository _health;
  final HabitRepository _habits;
  final ReadingGoalRepository _readingGoals;
  final UsageHistoryRepository _usage;
  final SettingsRepository _settings;

  /// Local calendar day of an instant column. Instants are stored as UTC
  /// seconds, so the day is worked out in the device's time zone.
  static const _localDay = "strftime('%Y-%m-%d', %s, 'unixepoch', 'localtime')";

  @override
  Future<InsightsRawData> load(DatePeriod span) async {
    final from = dateOnly(span.from);
    final to = dateOnly(span.to);
    final startKey = dayKey(from);
    final endKey = dayKey(to);
    final instantStart = from;
    final instantEnd = addDays(to, 1);

    final steps = await _healthDays(HealthMetricType.steps, from, to);
    final sleep = await _healthDays(HealthMetricType.sleepMinutes, from, to);

    final weightRecords = await _health
        .watchRange(HealthMetricType.weight, from: from, to: to)
        .first;
    // Same rule as the Health page: show the unit of the latest record.
    final weightUnit = weightRecords.isEmpty
        ? WeightUnit.kg
        : WeightUnit.fromLabel(weightRecords.first.unit);
    final weight = [
      for (final v in DailyAggregator.byDay(
        weightRecords,
        weightUnit: weightUnit,
      ))
        DayValue(v.day, v.value),
    ];

    final habits = (await _habits.watchHabits().first)
        .where((h) => h.isListed)
        .toList();
    final completionRows = await (_db.select(
      _db.habitCompletions,
    )..where((c) => c.date.isBetweenValues(startKey, endKey))).get();
    final completions = <int, Set<DateTime>>{};
    for (final r in completionRows) {
      final day = parseDayKey(r.date);
      if (day != null) {
        completions.putIfAbsent(r.habitId, () => {}).add(day);
      }
    }

    final goals = await _usage.getGoals();
    final totalGoal = goals.where((g) => g.isTotal).firstOrNull;

    return InsightsRawData(
      steps: steps,
      sleepMinutes: sleep,
      weight: weight,
      weightUnit: weightUnit,
      workouts: await _workouts(instantStart, instantEnd),
      meals: await _meals(instantStart, instantEnd),
      calorieTargets: await _calorieTargets(endKey),
      reading: await _reading(startKey, endKey),
      readingDailyGoal: (await _readingGoals.watchGoals().first).dailyPages,
      booksCompleted: await _booksCompleted(startKey, endKey),
      milestonesCompleted: await _milestonesCompleted(instantStart, instantEnd),
      screenTimeMinutes: await _screenTime(startKey, endKey),
      screenTimeStart: await _usage.watchHistoryStart().first,
      screenTimeDailyTargetMinutes: totalGoal?.target.inMinutes,
      stepsDailyTarget: await _settings.watchStepsTarget().first,
      habits: habits,
      habitCompletions: completions,
    );
  }

  Future<List<DayValue>> _healthDays(
    HealthMetricType type,
    DateTime from,
    DateTime to,
  ) async {
    final records = await _health.watchRange(type, from: from, to: to).first;
    return [
      for (final v in DailyAggregator.byDay(records)) DayValue(v.day, v.value),
    ];
  }

  Future<List<WorkoutDay>> _workouts(DateTime from, DateTime end) async {
    final rows = await _db
        .customSelect(
          'SELECT ${_localDay.replaceFirst('%s', 'started_at')} AS d, '
          'COUNT(*) AS n, SUM(duration_minutes) AS minutes '
          'FROM workouts WHERE started_at >= ? AND started_at < ? '
          'GROUP BY d ORDER BY d',
          variables: [Variable.withDateTime(from), Variable.withDateTime(end)],
          readsFrom: {_db.workouts},
        )
        .get();
    return [
      for (final r in rows)
        if (parseDayKey(r.read<String>('d')) case final day?)
          WorkoutDay(
            day: day,
            count: r.read<int>('n'),
            minutes: r.readNullable<int>('minutes') ?? 0,
          ),
    ];
  }

  Future<List<MealDay>> _meals(DateTime from, DateTime end) async {
    final rows = await _db
        .customSelect(
          'SELECT ${_localDay.replaceFirst('%s', 'logged_at')} AS d, '
          'COUNT(*) AS n, SUM(calories) AS kcal '
          'FROM meals WHERE logged_at >= ? AND logged_at < ? '
          'GROUP BY d ORDER BY d',
          variables: [Variable.withDateTime(from), Variable.withDateTime(end)],
          readsFrom: {_db.meals},
        )
        .get();
    return [
      for (final r in rows)
        if (parseDayKey(r.read<String>('d')) case final day?)
          MealDay(
            day: day,
            meals: r.read<int>('n'),
            calories: r.readNullable<double>('kcal'),
          ),
    ];
  }

  Future<List<CalorieTarget>> _calorieTargets(String endKey) async {
    final rows =
        await (_db.select(_db.nutritionTargets)
              ..where((t) => t.effectiveFrom.isSmallerOrEqualValue(endKey))
              ..orderBy([
                (t) => OrderingTerm.asc(t.effectiveFrom),
                (t) => OrderingTerm.asc(t.id),
              ]))
            .get();
    return [
      for (final r in rows)
        if (parseDayKey(r.effectiveFrom) case final day?)
          CalorieTarget(effectiveFrom: day, calories: r.calories),
    ];
  }

  Future<List<ReadingDay>> _reading(String startKey, String endKey) async {
    final rows = await _db
        .customSelect(
          'SELECT date AS d, SUM(end_page - start_page) AS pages, '
          'COUNT(*) AS n, SUM(duration_minutes) AS minutes '
          'FROM reading_sessions WHERE date BETWEEN ? AND ? '
          'GROUP BY date ORDER BY date',
          variables: [
            Variable.withString(startKey),
            Variable.withString(endKey),
          ],
          readsFrom: {_db.readingSessions},
        )
        .get();
    return [
      for (final r in rows)
        if (parseDayKey(r.read<String>('d')) case final day?)
          ReadingDay(
            day: day,
            pages: r.read<int>('pages'),
            sessions: r.read<int>('n'),
            minutes: r.readNullable<int>('minutes'),
          ),
    ];
  }

  Future<List<CompletedBook>> _booksCompleted(
    String startKey,
    String endKey,
  ) async {
    final rows =
        await (_db.select(_db.personalBooks)
              ..where(
                (b) =>
                    b.status.equals(BookStatus.completed.name) &
                    b.completedDate.isBetweenValues(startKey, endKey),
              )
              ..orderBy([(b) => OrderingTerm.asc(b.completedDate)]))
            .get();
    return [
      for (final r in rows)
        if (parseDayKey(r.completedDate) case final day?)
          CompletedBook(title: r.title, date: day),
    ];
  }

  Future<List<CompletedMilestone>> _milestonesCompleted(
    DateTime from,
    DateTime end,
  ) async {
    final rows = await _db
        .customSelect(
          'SELECT m.title AS title, g.title AS goal_title, '
          'm.completed_at AS done_at '
          'FROM goal_milestones m JOIN personal_goals g ON g.id = m.goal_id '
          'WHERE m.is_completed = 1 AND g.archived_at IS NULL '
          'AND m.completed_at >= ? AND m.completed_at < ? '
          'ORDER BY m.completed_at',
          variables: [Variable.withDateTime(from), Variable.withDateTime(end)],
          readsFrom: {_db.goalMilestones, _db.personalGoals},
        )
        .get();
    return [
      for (final r in rows)
        CompletedMilestone(
          title: r.read<String>('title'),
          goalTitle: r.read<String>('goal_title'),
          // Stored as UTC seconds.
          date: dateOnly(
            DateTime.fromMillisecondsSinceEpoch(r.read<int>('done_at') * 1000),
          ),
        ),
    ];
  }

  Future<List<DayValue>> _screenTime(String startKey, String endKey) async {
    final rows = await _db
        .customSelect(
          'SELECT day AS d, SUM(foreground_ms) AS ms FROM usage_daily '
          'WHERE day BETWEEN ? AND ? GROUP BY day ORDER BY day',
          variables: [
            Variable.withString(startKey),
            Variable.withString(endKey),
          ],
          readsFrom: {_db.usageDaily},
        )
        .get();
    return [
      for (final r in rows)
        if (parseDayKey(r.read<String>('d')) case final day?)
          DayValue(day, r.read<int>('ms') / Duration.millisecondsPerMinute),
    ];
  }
}
