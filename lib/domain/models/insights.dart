import '../services/trend_calculator.dart';
import 'habit.dart';
import 'health_metric.dart';
import 'insights_range.dart';

// -- Raw data: what the repository reads, one row per day -------------------

/// One value on one local day.
class DayValue {
  const DayValue(this.day, this.value);
  final DateTime day;
  final double value;
}

class WorkoutDay {
  const WorkoutDay({
    required this.day,
    required this.count,
    required this.minutes,
  });
  final DateTime day;
  final int count;
  final int minutes;
}

/// Meals logged on one day. [calories] is null when no logged meal had a
/// known calorie value, which is different from zero.
class MealDay {
  const MealDay({required this.day, required this.meals, this.calories});
  final DateTime day;
  final int meals;
  final double? calories;
}

/// A calorie target taking effect on [effectiveFrom]. A null [calories] means
/// the target was cleared.
class CalorieTarget {
  const CalorieTarget({required this.effectiveFrom, this.calories});
  final DateTime effectiveFrom;
  final double? calories;
}

class ReadingDay {
  const ReadingDay({
    required this.day,
    required this.pages,
    required this.sessions,
    this.minutes,
  });
  final DateTime day;
  final int pages;
  final int sessions;

  /// Null when no session of the day recorded a duration.
  final int? minutes;
}

class CompletedBook {
  const CompletedBook({required this.title, required this.date});
  final String title;
  final DateTime date;
}

class CompletedMilestone {
  const CompletedMilestone({
    required this.title,
    required this.goalTitle,
    required this.date,
  });
  final String title;
  final String goalTitle;
  final DateTime date;
}

/// Everything Insights reads for one span of days. Nothing here is computed
/// from other modules' figures: each list is stored data, grouped by day.
class InsightsRawData {
  const InsightsRawData({
    this.steps = const [],
    this.sleepMinutes = const [],
    this.weight = const [],
    this.weightUnit = WeightUnit.kg,
    this.workouts = const [],
    this.meals = const [],
    this.calorieTargets = const [],
    this.reading = const [],
    this.readingDailyGoal,
    this.booksCompleted = const [],
    this.milestonesCompleted = const [],
    this.screenTimeMinutes = const [],
    this.screenTimeStart,
    this.screenTimeDailyTargetMinutes,
    this.stepsDailyTarget,
    this.habits = const [],
    this.habitCompletions = const {},
  });

  const InsightsRawData.empty() : this();

  final List<DayValue> steps;
  final List<DayValue> sleepMinutes;

  /// In [weightUnit].
  final List<DayValue> weight;
  final WeightUnit weightUnit;
  final List<WorkoutDay> workouts;
  final List<MealDay> meals;
  final List<CalorieTarget> calorieTargets;
  final List<ReadingDay> reading;

  /// The reading goal as it is now. Goals keep no history.
  final int? readingDailyGoal;
  final List<CompletedBook> booksCompleted;
  final List<CompletedMilestone> milestonesCompleted;

  /// Total foreground minutes per day from stored usage snapshots.
  final List<DayValue> screenTimeMinutes;

  /// The first day screen time was stored, or null when none was.
  final DateTime? screenTimeStart;

  /// The daily total target as it is now, in minutes. Goals keep no history.
  final int? screenTimeDailyTargetMinutes;

  /// The daily steps target as it is now. Targets keep no history.
  final int? stepsDailyTarget;

  /// Habits that are listed (active, not archived).
  final List<Habit> habits;

  /// Completed days per habit id, limited to the span read.
  final Map<int, Set<DateTime>> habitCompletions;
}

// -- Report: what the engine produces ---------------------------------------

enum InsightMetric {
  habits,
  reading,
  sleep,
  steps,
  calories,
  nutritionLogging,
  calorieAdherence,
  screenTime,
}

/// Which way is better. [neutral] metrics never get an improved or declined
/// label.
enum MetricDirection { higherIsBetter, lowerIsBetter, neutral }

enum ChangeVerdict { improved, declined, steady, higher, lower }

/// The average (or rate) of a metric over one period, from days that have
/// data.
class PeriodStat {
  const PeriodStat({
    required this.value,
    required this.days,
    required this.total,
  });

  /// Average per day with data, or the rate for percentage metrics.
  final double value;

  /// Days with data.
  final int days;

  /// Sum over the period, where a sum is meaningful. Otherwise equal to
  /// [value].
  final double total;
}

class Comparison {
  const Comparison({
    required this.delta,
    required this.relative,
    required this.verdict,
  });

  /// Current minus previous, in the metric's own unit. For percentage
  /// metrics this is percentage points.
  final double delta;

  /// Delta as a fraction of the previous value. Null when that value is 0.
  final double? relative;
  final ChangeVerdict verdict;
}

/// Why a figure is not shown.
enum DataGap {
  /// No data in the period.
  none,

  /// Some data, but below the minimum.
  tooFew,
}

class MetricReport {
  const MetricReport({
    required this.metric,
    required this.direction,
    required this.current,
    required this.previous,
    required this.comparison,
    required this.series,
    required this.currentDays,
    required this.previousDays,
    required this.minDays,
    this.note,
  });

  final InsightMetric metric;
  final MetricDirection direction;

  /// Null when the current period has fewer than [minDays] days of data.
  final PeriodStat? current;
  final PeriodStat? previous;

  /// Null unless both periods reach [minDays].
  final Comparison? comparison;

  /// One point per chart bucket of the current period. Buckets without data
  /// are null.
  final List<TrendPoint> series;

  /// Days with data, even when below the minimum.
  final int currentDays;
  final int previousDays;
  final int minDays;

  /// Extra context, for example that history starts later than the period.
  final String? note;

  bool get hasEnoughData => current != null;
  bool get canCompare => comparison != null;

  DataGap? get gap =>
      hasEnoughData ? null : (currentDays == 0 ? DataGap.none : DataGap.tooFew);

  /// True when at least two buckets have a value, so a chart says something.
  bool get canChart => series.where((p) => p.value != null).length >= 2;
}

class WeightReport {
  const WeightReport({
    required this.unit,
    required this.entries,
    required this.first,
    required this.last,
    required this.series,
  });

  final WeightUnit unit;

  /// Days with a weight in the period.
  final int entries;

  /// Null below two entries.
  final double? first;
  final double? last;
  final List<TrendPoint> series;

  bool get enough => entries >= minWeightEntries && first != null;

  /// Last minus first. Shown without a good or bad label.
  double? get change => enough ? last! - first! : null;

  bool get canChart => series.where((p) => p.value != null).length >= 2;
}

class WorkoutSummary {
  const WorkoutSummary({
    required this.count,
    required this.minutes,
    required this.activeDays,
  });

  final int count;
  final int minutes;
  final int activeDays;

  bool get hasData => count > 0;
}

enum MilestoneKind { habitStreak, booksCompleted, goalMilestones, bestSteps }

class Milestone {
  const Milestone({
    required this.kind,
    required this.title,
    required this.detail,
  });

  final MilestoneKind kind;
  final String title;
  final String detail;
}

enum InsightKind { improvement, decline, consistency, goal }

class InsightItem {
  const InsightItem({
    required this.kind,
    required this.title,
    required this.detail,
    this.metric,
  });

  final InsightKind kind;
  final InsightMetric? metric;
  final String title;
  final String detail;
}

/// Everything the Insights page shows for one range.
class InsightsReport {
  const InsightsReport({
    required this.range,
    required this.habits,
    required this.reading,
    required this.sleep,
    required this.steps,
    required this.calories,
    required this.nutritionLogging,
    required this.calorieAdherence,
    required this.screenTime,
    required this.weight,
    required this.workouts,
    required this.milestones,
    required this.insights,
    required this.hasAnyData,
  });

  final InsightsRange range;
  final MetricReport habits;
  final MetricReport reading;
  final MetricReport sleep;
  final MetricReport steps;
  final MetricReport calories;
  final MetricReport nutritionLogging;
  final MetricReport calorieAdherence;
  final MetricReport screenTime;
  final WeightReport weight;
  final WorkoutSummary workouts;
  final List<Milestone> milestones;
  final List<InsightItem> insights;

  /// False when nothing at all is stored for the current period.
  final bool hasAnyData;
}

// -- Minimum data rules ------------------------------------------------------

/// Averages and comparisons need this many days with data in each period.
const minDaysForAverage = 3;

/// A weight change needs this many days with a weight.
const minWeightEntries = 2;

/// Consistency figures need a period at least this long.
const minDaysForConsistency = 7;

/// A habit streak shorter than this is not called a milestone.
const minStreakForMilestone = 3;

/// Calorie adherence counts a day as on target within this share of it.
const calorieTolerance = 0.10;
