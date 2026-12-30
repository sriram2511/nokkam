import '../../core/utils/date_utils.dart';

/// A run of whole local days, both ends included.
class DatePeriod {
  const DatePeriod(this.from, this.to);

  final DateTime from;
  final DateTime to;

  int get days => calendarDaysBetween(from, to) + 1;

  bool contains(DateTime day) {
    final d = dateOnly(day);
    return !d.isBefore(from) && !d.isAfter(to);
  }

  @override
  bool operator ==(Object other) =>
      other is DatePeriod && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);

  @override
  String toString() => 'DatePeriod(${dayKey(from)}..${dayKey(to)})';
}

enum InsightsPreset {
  week('Week'),
  month('Month'),
  threeMonths('3 months'),
  custom('Custom');

  const InsightsPreset(this.label);
  final String label;
}

/// How a chart groups days.
enum ChartBucket { day, week, month }

/// Longest custom range: 12 months.
const maxCustomRangeDays = 366;

/// Up to this many days a chart shows one point per day.
const dailyBucketMaxDays = 31;

/// Up to this many days (about 6 months) a chart shows one point per week.
/// Longer ranges are grouped by month.
const weeklyBucketMaxDays = 186;

ChartBucket bucketFor(int days) {
  if (days <= dailyBucketMaxDays) return ChartBucket.day;
  if (days <= weeklyBucketMaxDays) return ChartBucket.week;
  return ChartBucket.month;
}

/// Splits [period] into chart buckets, oldest first. Weeks are seven days
/// counted from the start of the period. Months are calendar months cut to
/// the period.
List<DatePeriod> bucketsOf(DatePeriod period, ChartBucket bucket) {
  final out = <DatePeriod>[];
  var start = period.from;
  while (!start.isAfter(period.to)) {
    final DateTime naturalEnd = switch (bucket) {
      ChartBucket.day => start,
      ChartBucket.week => addDays(start, 6),
      ChartBucket.month => DateTime(start.year, start.month + 1, 0),
    };
    final end = naturalEnd.isAfter(period.to) ? period.to : naturalEnd;
    out.add(DatePeriod(start, end));
    start = addDays(end, 1);
  }
  return out;
}

/// The period being looked at and the one it is compared with.
class InsightsRange {
  const InsightsRange._({
    required this.preset,
    required this.current,
    required this.previous,
  });

  final InsightsPreset preset;
  final DatePeriod current;
  final DatePeriod previous;

  /// Previous period start to current period end. One query covers both.
  DatePeriod get span => DatePeriod(previous.from, current.to);

  ChartBucket get bucket => bucketFor(current.days);

  /// Last 7 days against the 7 days before.
  factory InsightsRange.week(DateTime today) {
    final t = dateOnly(today);
    return InsightsRange._(
      preset: InsightsPreset.week,
      current: DatePeriod(addDays(t, -6), t),
      previous: DatePeriod(addDays(t, -13), addDays(t, -7)),
    );
  }

  /// This calendar month so far against the whole previous calendar month.
  factory InsightsRange.month(DateTime today) {
    final t = dateOnly(today);
    return InsightsRange._(
      preset: InsightsPreset.month,
      current: DatePeriod(DateTime(t.year, t.month, 1), t),
      previous: DatePeriod(
        DateTime(t.year, t.month - 1, 1),
        DateTime(t.year, t.month, 0),
      ),
    );
  }

  /// This calendar month and the two before it, against the three calendar
  /// months before those.
  factory InsightsRange.threeMonths(DateTime today) {
    final t = dateOnly(today);
    return InsightsRange._(
      preset: InsightsPreset.threeMonths,
      current: DatePeriod(DateTime(t.year, t.month - 2, 1), t),
      previous: DatePeriod(
        DateTime(t.year, t.month - 5, 1),
        DateTime(t.year, t.month - 2, 0),
      ),
    );
  }

  /// [from] to [to], against the period of equal length just before it.
  /// Throws [ArgumentError] when the range is reversed, reaches past [today]
  /// or is longer than [maxCustomRangeDays].
  factory InsightsRange.custom(DateTime from, DateTime to, DateTime today) {
    final f = dateOnly(from);
    final e = dateOnly(to);
    final t = dateOnly(today);
    if (e.isBefore(f)) {
      throw ArgumentError('The range ends before it starts.');
    }
    if (e.isAfter(t)) {
      throw ArgumentError('The range cannot end in the future.');
    }
    final current = DatePeriod(f, e);
    if (current.days > maxCustomRangeDays) {
      throw ArgumentError('Choose a range of 12 months or less.');
    }
    return InsightsRange._(
      preset: InsightsPreset.custom,
      current: current,
      previous: DatePeriod(addDays(f, -current.days), addDays(f, -1)),
    );
  }

  factory InsightsRange.of(
    InsightsPreset preset,
    DateTime today, {
    DateTime? from,
    DateTime? to,
  }) => switch (preset) {
    InsightsPreset.week => InsightsRange.week(today),
    InsightsPreset.month => InsightsRange.month(today),
    InsightsPreset.threeMonths => InsightsRange.threeMonths(today),
    InsightsPreset.custom => InsightsRange.custom(
      from ?? addDays(today, -29),
      to ?? today,
      today,
    ),
  };

  @override
  bool operator ==(Object other) =>
      other is InsightsRange &&
      other.preset == preset &&
      other.current == current &&
      other.previous == previous;

  @override
  int get hashCode => Object.hash(preset, current, previous);
}
