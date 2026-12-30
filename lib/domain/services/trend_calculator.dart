import '../../core/utils/date_utils.dart';
import 'daily_aggregator.dart';

/// A point on a chart. [value] is null on days without data.
class TrendPoint {
  const TrendPoint({required this.start, required this.value});

  /// First day covered by the point.
  final DateTime start;
  final double? value;
}

/// Average of this week against last week. A week is the 7 days ending today.
class WeekComparison {
  const WeekComparison({
    required this.currentAverage,
    required this.previousAverage,
    required this.currentDays,
    required this.currentTotal,
  });

  final double? currentAverage;
  final double? previousAverage;

  /// Days of the current week that have data.
  final int currentDays;
  final double currentTotal;

  /// Null unless both weeks have data.
  double? get delta => (currentAverage == null || previousAverage == null)
      ? null
      : currentAverage! - previousAverage!;
}

abstract final class TrendCalculator {
  /// One point per day for the last [days] days ending [today], oldest first.
  static List<TrendPoint> lastDays(
    List<DailyValue> series,
    DateTime today,
    int days,
  ) {
    final byDay = {for (final v in series) v.day: v.value};
    final end = dateOnly(today);
    return [
      for (var i = days - 1; i >= 0; i--)
        () {
          final d = DateTime(end.year, end.month, end.day - i);
          return TrendPoint(start: d, value: byDay[d]);
        }(),
    ];
  }

  /// One point per 7-day block for the last [weeks] blocks ending [today],
  /// oldest first. Each value is the average of the days that have data.
  static List<TrendPoint> lastWeeks(
    List<DailyValue> series,
    DateTime today,
    int weeks,
  ) {
    final end = dateOnly(today);
    return [
      for (var w = weeks - 1; w >= 0; w--)
        () {
          final start = DateTime(end.year, end.month, end.day - (w * 7 + 6));
          final stop = DateTime(end.year, end.month, end.day - w * 7);
          return TrendPoint(start: start, value: _average(series, start, stop));
        }(),
    ];
  }

  static WeekComparison compare(List<DailyValue> series, DateTime today) {
    final end = dateOnly(today);
    final curStart = DateTime(end.year, end.month, end.day - 6);
    final prevStart = DateTime(end.year, end.month, end.day - 13);
    final prevEnd = DateTime(end.year, end.month, end.day - 7);
    final current = _inRange(series, curStart, end);
    return WeekComparison(
      currentAverage: _average(series, curStart, end),
      previousAverage: _average(series, prevStart, prevEnd),
      currentDays: current.length,
      currentTotal: current.fold(0.0, (sum, v) => sum + v.value),
    );
  }

  static List<DailyValue> _inRange(
    List<DailyValue> series,
    DateTime from,
    DateTime to,
  ) =>
      series.where((v) => !v.day.isBefore(from) && !v.day.isAfter(to)).toList();

  static double? _average(List<DailyValue> series, DateTime from, DateTime to) {
    final items = _inRange(series, from, to);
    if (items.isEmpty) return null;
    return items.fold(0.0, (sum, v) => sum + v.value) / items.length;
  }
}
