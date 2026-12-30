import 'dart:math' as math;

import '../../core/utils/date_utils.dart';
import '../models/habit.dart';
import '../models/insights.dart';
import '../models/insights_range.dart';
import 'habit_stats.dart';
import 'insights_format.dart';
import 'trend_calculator.dart';

/// One day's contribution to a metric. A period's figure is the sum of
/// [num] over the sum of [den], times a scale.
///
/// [hasData] marks days that count toward the minimum-data rule. A day can
/// carry a [den] without data: a day with no meal logged counts as a day in
/// the period, but not as a day with data.
class _Obs {
  const _Obs(this.day, this.num, {this.den = 1, this.hasData = true});
  final DateTime day;
  final double num;
  final double den;
  final bool hasData;
}

/// Turns stored per-day figures into the Insights report.
///
/// Rules that hold for every metric:
/// - Only stored days count. Nothing is filled in or estimated.
/// - A period's figure needs [minDaysForAverage] days with data. A comparison
///   needs that in both periods. Below it, the figure is null.
/// - "Improved" and "declined" only exist where one direction is better
///   (habits, reading, steps, screen time, meal logging, calorie target).
///   Sleep, calories and weight change are reported without a verdict.
/// - Metrics are never combined with each other.
/// - Steps, calories and screen time leave out today: the day is not over, so
///   its total would drag an average down.
abstract final class InsightsEngine {
  static InsightsReport build({
    required InsightsRawData data,
    required InsightsRange range,
    required DateTime today,
  }) {
    final t = dateOnly(today);
    final current = range.current;

    final habitCounts = habitDayCounts(
      habits: data.habits,
      completions: data.habitCompletions,
      from: range.span.from,
      to: _min(range.span.to, t),
    );

    final habits = _metric(
      InsightMetric.habits,
      MetricDirection.higherIsBetter,
      [
        for (final c in habitCounts)
          _Obs(c.day, c.completed.toDouble(), den: c.scheduled.toDouble()),
      ],
      range,
      scale: 100,
      absTol: _percentTolerance,
    );

    final readingByDay = {for (final r in data.reading) dateOnly(r.day): r};
    final reading = _metric(
      InsightMetric.reading,
      MetricDirection.higherIsBetter,
      [
        // Every day counts toward pages per day; only days with a session
        // count as days with data.
        for (
          var d = range.span.from;
          !d.isAfter(range.span.to);
          d = addDays(d, 1)
        )
          _Obs(
            d,
            (readingByDay[d]?.pages ?? 0).toDouble(),
            hasData: (readingByDay[d]?.pages ?? 0) > 0,
          ),
      ],
      range,
    );

    final sleep = _metric(
      InsightMetric.sleep,
      MetricDirection.neutral,
      _values(data.sleepMinutes),
      range,
    );

    final steps = _metric(
      InsightMetric.steps,
      MetricDirection.higherIsBetter,
      _values(data.steps, exclude: t),
      range,
    );

    final screenStart = data.screenTimeStart;
    final screenTime = _metric(
      InsightMetric.screenTime,
      MetricDirection.lowerIsBetter,
      _values(data.screenTimeMinutes, exclude: t),
      range,
      note: screenStart != null && screenStart.isAfter(range.span.from)
          ? 'Screen-time history starts on '
                '${formatShortDate(screenStart, today: t)}.'
          : null,
    );

    final calories = _metric(InsightMetric.calories, MetricDirection.neutral, [
      for (final m in data.meals)
        if (m.calories != null && dateOnly(m.day) != t)
          _Obs(dateOnly(m.day), m.calories!),
    ], range);

    final loggedDays = {
      for (final m in data.meals)
        if (m.meals > 0) dateOnly(m.day),
    };
    final nutritionLogging = _metric(
      InsightMetric.nutritionLogging,
      MetricDirection.higherIsBetter,
      [
        for (
          var d = range.span.from;
          !d.isAfter(range.span.to);
          d = addDays(d, 1)
        )
          _Obs(
            d,
            loggedDays.contains(d) ? 1 : 0,
            hasData: loggedDays.contains(d),
          ),
      ],
      range,
      scale: 100,
      absTol: _percentTolerance,
      minPeriodDays: minDaysForConsistency,
      withSeries: false,
    );

    final calorieAdherence = _metric(
      InsightMetric.calorieAdherence,
      MetricDirection.higherIsBetter,
      [
        for (final m in data.meals)
          if (m.calories != null && dateOnly(m.day) != t)
            if (_targetOn(data.calorieTargets, dateOnly(m.day))
                case final target?)
              _Obs(
                dateOnly(m.day),
                (m.calories! - target).abs() <= target * calorieTolerance
                    ? 1
                    : 0,
              ),
      ],
      range,
      scale: 100,
      absTol: _percentTolerance,
      withSeries: false,
    );

    final weight = _weight(data, range);
    final workouts = _workouts(data, current);
    final milestones = _milestones(data, range, t);

    final hasAnyData =
        habitCounts.any((c) => current.contains(c.day)) ||
        _anyIn(data.steps.map((v) => v.day), current) ||
        _anyIn(data.sleepMinutes.map((v) => v.day), current) ||
        _anyIn(data.weight.map((v) => v.day), current) ||
        _anyIn(data.workouts.map((v) => v.day), current) ||
        _anyIn(data.meals.map((v) => v.day), current) ||
        _anyIn(data.reading.map((v) => v.day), current) ||
        _anyIn(data.screenTimeMinutes.map((v) => v.day), current) ||
        data.booksCompleted.isNotEmpty ||
        data.milestonesCompleted.isNotEmpty;

    return InsightsReport(
      range: range,
      habits: habits,
      reading: reading,
      sleep: sleep,
      steps: steps,
      calories: calories,
      nutritionLogging: nutritionLogging,
      calorieAdherence: calorieAdherence,
      screenTime: screenTime,
      weight: weight,
      workouts: workouts,
      milestones: milestones,
      insights: _insights(
        data: data,
        range: range,
        today: t,
        habitCounts: habitCounts,
        reports: [
          habits,
          reading,
          steps,
          screenTime,
          nutritionLogging,
          calorieAdherence,
        ],
        logging: nutritionLogging,
        reading: reading,
        screenTime: screenTime,
        calorieAdherence: calorieAdherence,
      ),
      hasAnyData: hasAnyData,
    );
  }

  /// How far two values may differ and still count as "steady", as a share
  /// of the earlier value.
  static const _relativeTolerance = 0.05;

  /// Steady band for percentages, in percentage points.
  static const _percentTolerance = 3.0;

  /// Compares [current] with [previous]. Within the steady band the verdict
  /// is [ChangeVerdict.steady]. For neutral metrics a real change is
  /// [ChangeVerdict.higher] or [ChangeVerdict.lower], never good or bad.
  static Comparison compare(
    double current,
    double previous,
    MetricDirection direction, {
    double relativeTolerance = _relativeTolerance,
    double absoluteTolerance = 0,
  }) {
    final delta = current - previous;
    final band = math.max(
      absoluteTolerance,
      relativeTolerance * previous.abs(),
    );
    final ChangeVerdict verdict;
    if (delta.abs() <= band) {
      verdict = ChangeVerdict.steady;
    } else {
      final up = delta > 0;
      verdict = switch (direction) {
        MetricDirection.higherIsBetter =>
          up ? ChangeVerdict.improved : ChangeVerdict.declined,
        MetricDirection.lowerIsBetter =>
          up ? ChangeVerdict.declined : ChangeVerdict.improved,
        MetricDirection.neutral =>
          up ? ChangeVerdict.higher : ChangeVerdict.lower,
      };
    }
    return Comparison(
      delta: delta,
      relative: previous == 0 ? null : delta / previous.abs(),
      verdict: verdict,
    );
  }

  static DateTime _min(DateTime a, DateTime b) => a.isBefore(b) ? a : b;

  static bool _anyIn(Iterable<DateTime> days, DatePeriod p) =>
      days.any(p.contains);

  static List<_Obs> _values(List<DayValue> values, {DateTime? exclude}) => [
    for (final v in values)
      if (dateOnly(v.day) != exclude) _Obs(dateOnly(v.day), v.value),
  ];

  /// The calorie target in effect on [day]: the latest one on or before it.
  /// Null when none was set, or when the latest was cleared.
  static double? _targetOn(List<CalorieTarget> targets, DateTime day) {
    CalorieTarget? latest;
    for (final t in targets) {
      final from = dateOnly(t.effectiveFrom);
      if (from.isAfter(day)) continue;
      if (latest == null || !from.isBefore(dateOnly(latest.effectiveFrom))) {
        latest = t;
      }
    }
    final kcal = latest?.calories;
    return (kcal == null || kcal <= 0) ? null : kcal;
  }

  static _PeriodFigures _figures(List<_Obs> obs, DatePeriod p) {
    var num = 0.0;
    var den = 0.0;
    var days = 0;
    for (final o in obs) {
      if (!p.contains(o.day)) continue;
      num += o.num;
      den += o.den;
      if (o.hasData) days++;
    }
    return _PeriodFigures(num, den, days);
  }

  static MetricReport _metric(
    InsightMetric metric,
    MetricDirection direction,
    List<_Obs> obs,
    InsightsRange range, {
    double scale = 1,
    double relativeTolerance = _relativeTolerance,
    double absTol = 0,
    int minPeriodDays = 0,
    bool withSeries = true,
    String? note,
  }) {
    PeriodStat? stat(DatePeriod p, _PeriodFigures f) =>
        f.days >= minDaysForAverage && p.days >= minPeriodDays && f.den > 0
        ? PeriodStat(value: f.num / f.den * scale, days: f.days, total: f.num)
        : null;

    final cur = _figures(obs, range.current);
    final prev = _figures(obs, range.previous);
    final current = stat(range.current, cur);
    final previous = stat(range.previous, prev);

    final series = <TrendPoint>[];
    if (withSeries) {
      for (final b in bucketsOf(range.current, range.bucket)) {
        final f = _figures(obs, b);
        series.add(
          TrendPoint(
            start: b.from,
            value: f.days > 0 && f.den > 0 ? f.num / f.den * scale : null,
          ),
        );
      }
    }

    return MetricReport(
      metric: metric,
      direction: direction,
      current: current,
      previous: previous,
      comparison: current != null && previous != null
          ? compare(
              current.value,
              previous.value,
              direction,
              relativeTolerance: relativeTolerance,
              absoluteTolerance: absTol,
            )
          : null,
      series: series,
      currentDays: cur.days,
      previousDays: prev.days,
      minDays: minDaysForAverage,
      note: note,
    );
  }

  static WeightReport _weight(InsightsRawData data, InsightsRange range) {
    final days = [
      for (final v in data.weight)
        if (range.current.contains(v.day)) v,
    ]..sort((a, b) => a.day.compareTo(b.day));

    final series = [
      for (final b in bucketsOf(range.current, range.bucket))
        () {
          final inBucket = [
            for (final v in days)
              if (b.contains(v.day)) v.value,
          ];
          return TrendPoint(
            start: b.from,
            value: inBucket.isEmpty
                ? null
                : inBucket.reduce((a, c) => a + c) / inBucket.length,
          );
        }(),
    ];

    return WeightReport(
      unit: data.weightUnit,
      entries: days.length,
      first: days.length >= minWeightEntries ? days.first.value : null,
      last: days.length >= minWeightEntries ? days.last.value : null,
      series: series,
    );
  }

  static WorkoutSummary _workouts(InsightsRawData data, DatePeriod current) {
    var count = 0;
    var minutes = 0;
    var days = 0;
    for (final w in data.workouts) {
      if (!current.contains(w.day)) continue;
      count += w.count;
      minutes += w.minutes;
      days++;
    }
    return WorkoutSummary(count: count, minutes: minutes, activeDays: days);
  }

  static List<Milestone> _milestones(
    InsightsRawData data,
    InsightsRange range,
    DateTime today,
  ) {
    final current = range.current;
    final out = <Milestone>[];

    Habit? bestHabit;
    var bestStreak = 0;
    for (final h in data.habits) {
      final streak = calculateHabitStatsInWindow(
        habit: h,
        completions: data.habitCompletions[h.id] ?? const <DateTime>{},
        from: current.from,
        to: current.to,
      ).longestStreak;
      if (streak > bestStreak) {
        bestStreak = streak;
        bestHabit = h;
      }
    }
    if (bestHabit != null && bestStreak >= minStreakForMilestone) {
      out.add(
        Milestone(
          kind: MilestoneKind.habitStreak,
          title: '$bestStreak-day habit streak',
          detail: '${bestHabit.name}, the longest in this period',
        ),
      );
    }

    final books = [
      for (final b in data.booksCompleted)
        if (current.contains(b.date)) b,
    ];
    if (books.isNotEmpty) {
      out.add(
        Milestone(
          kind: MilestoneKind.booksCompleted,
          title: books.length == 1
              ? '1 book completed'
              : '${books.length} books completed',
          detail: _names([for (final b in books) b.title]),
        ),
      );
    }

    final done = [
      for (final m in data.milestonesCompleted)
        if (current.contains(m.date)) m,
    ];
    if (done.isNotEmpty) {
      out.add(
        Milestone(
          kind: MilestoneKind.goalMilestones,
          title: done.length == 1
              ? '1 goal milestone completed'
              : '${done.length} goal milestones completed',
          detail: _names([for (final m in done) '${m.goalTitle}: ${m.title}']),
        ),
      );
    }

    DayValue? bestSteps;
    for (final v in data.steps) {
      if (!current.contains(v.day) || v.value <= 0) continue;
      if (bestSteps == null || v.value > bestSteps.value) bestSteps = v;
    }
    if (bestSteps != null) {
      out.add(
        Milestone(
          kind: MilestoneKind.bestSteps,
          title: '${formatInt(bestSteps.value)} steps in a day',
          detail: 'Best day, ${formatShortDate(bestSteps.day, today: today)}',
        ),
      );
    }
    return out;
  }

  /// Up to three names, then a count of the rest.
  static String _names(List<String> names) {
    if (names.length <= 3) return names.join(', ');
    return '${names.take(3).join(', ')} and ${names.length - 3} more';
  }

  static List<InsightItem> _insights({
    required InsightsRawData data,
    required InsightsRange range,
    required DateTime today,
    required List<HabitDayCount> habitCounts,
    required List<MetricReport> reports,
    required MetricReport logging,
    required MetricReport reading,
    required MetricReport screenTime,
    required MetricReport calorieAdherence,
  }) {
    final items = <InsightItem>[];
    final current = range.current;

    // Improvements and declines: only metrics with a better direction, and
    // only where both periods have enough data.
    for (final r in reports) {
      final c = r.comparison;
      final now = r.current;
      final before = r.previous;
      if (c == null || now == null || before == null) continue;
      final improved = c.verdict == ChangeVerdict.improved;
      final declined = c.verdict == ChangeVerdict.declined;
      if (!improved && !declined) continue;
      items.add(
        InsightItem(
          kind: improved ? InsightKind.improvement : InsightKind.decline,
          metric: r.metric,
          title:
              '${metricLabel(r.metric)} ${improved ? 'improved' : 'declined'}',
          detail:
              '${formatMetricPerDay(r.metric, now.value)}, against '
              '${formatMetricPerDay(r.metric, before.value)} in the '
              'previous period.',
        ),
      );
    }

    // Consistency: plain counts of days, from the current period only.
    final periodDays = current.days;
    final longEnough = periodDays >= minDaysForConsistency;
    if (longEnough && logging.current != null) {
      items.add(
        InsightItem(
          kind: InsightKind.consistency,
          metric: InsightMetric.nutritionLogging,
          title: 'Meals logged on ${logging.currentDays} of $periodDays days',
          detail: 'Days with no meal logged are not counted as eating nothing.',
        ),
      );
    }
    if (longEnough && reading.currentDays >= minDaysForAverage) {
      items.add(
        InsightItem(
          kind: InsightKind.consistency,
          metric: InsightMetric.reading,
          title: 'Read on ${reading.currentDays} of $periodDays days',
          detail: '${formatInt(reading.current?.total ?? 0)} pages in total.',
        ),
      );
    }
    final weekday = _habitWeekdayPattern(habitCounts, current);
    if (weekday != null) items.add(weekday);

    // Goal completion, against goals as they are now.
    final readingGoal = data.readingDailyGoal;
    if (longEnough && readingGoal != null && readingGoal > 0) {
      final met = data.reading
          .where((r) => current.contains(r.day) && r.pages >= readingGoal)
          .length;
      items.add(
        InsightItem(
          kind: InsightKind.goal,
          metric: InsightMetric.reading,
          title: 'Reading goal met on $met of $periodDays days',
          detail: '$readingGoal pages a day, your current goal.',
        ),
      );
    }

    final screenTarget = data.screenTimeDailyTargetMinutes;
    if (screenTarget != null && screenTarget > 0) {
      final days = [
        for (final v in data.screenTimeMinutes)
          if (current.contains(v.day) && dateOnly(v.day) != today) v,
      ];
      if (days.length >= minDaysForAverage) {
        final met = days.where((v) => v.value <= screenTarget).length;
        items.add(
          InsightItem(
            kind: InsightKind.goal,
            metric: InsightMetric.screenTime,
            title: 'Screen-time target kept on $met of ${days.length} days',
            detail:
                'Target ${formatDuration(Duration(minutes: screenTarget))} '
                'a day, your current target.',
          ),
        );
      }
    }

    final stepsTarget = data.stepsDailyTarget;
    if (stepsTarget != null && stepsTarget > 0) {
      final days = [
        for (final v in data.steps)
          if (current.contains(v.day) && dateOnly(v.day) != today) v,
      ];
      if (days.length >= minDaysForAverage) {
        final met = days.where((v) => v.value >= stepsTarget).length;
        items.add(
          InsightItem(
            kind: InsightKind.goal,
            metric: InsightMetric.steps,
            title: 'Steps target reached on $met of ${days.length} days',
            detail:
                'Target ${formatInt(stepsTarget)} steps a day, your current '
                'target.',
          ),
        );
      }
    }

    final adherence = calorieAdherence.current;
    if (adherence != null) {
      final onTarget = (adherence.total).round();
      items.add(
        InsightItem(
          kind: InsightKind.goal,
          metric: InsightMetric.calorieAdherence,
          title:
              'Calories within 10% of target on $onTarget of '
              '${calorieAdherence.currentDays} logged days',
          detail: 'Only days with logged calories and a target are counted.',
        ),
      );
    }
    return items;
  }

  /// Names the weekdays on which scheduled habits are completed most and
  /// least. Needs about a month of data, three scheduled days per weekday and
  /// a clear gap, so a coincidence in a few days is not reported.
  static InsightItem? _habitWeekdayPattern(
    List<HabitDayCount> counts,
    DatePeriod current,
  ) {
    if (current.days < 28) return null;
    final scheduled = List.filled(8, 0);
    final completed = List.filled(8, 0);
    final dayCount = List.filled(8, 0);
    for (final c in counts) {
      if (!current.contains(c.day)) continue;
      scheduled[c.day.weekday] += c.scheduled;
      completed[c.day.weekday] += c.completed;
      dayCount[c.day.weekday]++;
    }
    final rates = <int, double>{
      for (var w = 1; w <= 7; w++)
        if (dayCount[w] >= 3 && scheduled[w] > 0)
          w: completed[w] / scheduled[w] * 100,
    };
    if (rates.length < 2) return null;
    final ordered = rates.entries.toList()
      ..sort((a, b) {
        final byRate = b.value.compareTo(a.value);
        return byRate != 0 ? byRate : a.key.compareTo(b.key);
      });
    final best = ordered.first;
    final worst = ordered.last;
    if (best.value - worst.value < 20) return null;
    return InsightItem(
      kind: InsightKind.consistency,
      metric: InsightMetric.habits,
      title:
          'Habits completed most on ${_weekdayName(best.key)}, '
          'least on ${_weekdayName(worst.key)}',
      detail:
          '${best.value.round()}% on ${_weekdayName(best.key)}s and '
          '${worst.value.round()}% on ${_weekdayName(worst.key)}s, '
          'in this period.',
    );
  }

  static String _weekdayName(int weekday) => const [
    '',
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ][weekday];
}

class _PeriodFigures {
  const _PeriodFigures(this.num, this.den, this.days);
  final double num;
  final double den;
  final int days;
}
