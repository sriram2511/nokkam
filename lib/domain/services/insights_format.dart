import '../../core/utils/date_utils.dart';
import '../models/insights.dart';
import '../models/insights_range.dart';

/// Plain-text figures for each metric. The engine and the page both use
/// these, so a number reads the same everywhere.

bool isPercentMetric(InsightMetric metric) => switch (metric) {
  InsightMetric.habits ||
  InsightMetric.nutritionLogging ||
  InsightMetric.calorieAdherence => true,
  _ => false,
};

String metricLabel(InsightMetric metric) => switch (metric) {
  InsightMetric.habits => 'Habit completion',
  InsightMetric.reading => 'Reading',
  InsightMetric.sleep => 'Sleep',
  InsightMetric.steps => 'Daily steps',
  InsightMetric.calories => 'Calories',
  InsightMetric.nutritionLogging => 'Meal logging',
  InsightMetric.calorieAdherence => 'Calorie target',
  InsightMetric.screenTime => 'Screen time',
};

String _duration(double minutes) =>
    formatDuration(Duration(minutes: minutes.round()));

/// A value with its unit, such as `72%`, `5h 40m` or `8,200`.
String formatMetricValue(InsightMetric metric, double value) =>
    switch (metric) {
      InsightMetric.habits ||
      InsightMetric.nutritionLogging ||
      InsightMetric.calorieAdherence => '${value.round()}%',
      InsightMetric.reading => '${trimDecimal(value)} pages',
      InsightMetric.sleep || InsightMetric.screenTime => _duration(value),
      InsightMetric.steps => formatInt(value),
      InsightMetric.calories => '${formatInt(value)} kcal',
    };

/// A value with its unit and period, such as `8,200 steps a day`.
String formatMetricPerDay(InsightMetric metric, double value) =>
    switch (metric) {
      InsightMetric.habits => '${value.round()}% of habit days',
      InsightMetric.nutritionLogging => '${value.round()}% of days',
      InsightMetric.calorieAdherence => '${value.round()}% of logged days',
      InsightMetric.reading => '${trimDecimal(value)} pages a day',
      InsightMetric.steps => '${formatInt(value)} steps a day',
      InsightMetric.sleep => '${_duration(value)} a night',
      InsightMetric.screenTime => '${_duration(value)} a day',
      InsightMetric.calories => '${formatInt(value)} kcal a day',
    };

/// A signed change, such as `+6 pts` or `-25m`.
String formatMetricDelta(InsightMetric metric, double delta) {
  final sign = delta < 0 ? '-' : '+';
  final size = delta.abs();
  if (isPercentMetric(metric)) return '$sign${size.round()} pts';
  return '$sign${formatMetricValue(metric, size)}';
}

/// `5 Jan - 11 Jan`, with the year on any date outside [today]'s year.
String formatPeriod(DatePeriod p, DateTime today) =>
    '${formatShortDate(p.from, today: today)} \u2013 '
    '${formatShortDate(p.to, today: today)}';

/// Names a chart point that covers a week or a month.
String formatBucketLabel(DateTime start, ChartBucket bucket, DateTime today) =>
    switch (bucket) {
      ChartBucket.day => formatShortDate(start, today: today),
      ChartBucket.week => 'Week of ${formatShortDate(start, today: today)}',
      ChartBucket.month =>
        '${formatShortDate(start).replaceFirst(RegExp(r'^\d+ '), '')} '
            '${start.year}',
    };
