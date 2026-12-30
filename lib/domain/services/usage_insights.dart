import '../../core/utils/date_utils.dart';
import '../models/screen_time.dart';
import '../models/usage_history.dart';

/// How many past days we ask Android for. Android keeps detailed events for
/// roughly a week, and the oldest retained day can be partial, so this stays
/// below that. Nothing older is ever invented.
const usageBackfillDays = 6;

/// Past days (oldest first) that should be read from Android: those never
/// stored, and those stored only from a same-day snapshot, which may have been
/// taken before the day ended.
List<DateTime> daysToBackfill(
  DateTime today,
  Map<String, UsageSnapshotSource> stored, {
  int maxDays = usageBackfillDays,
}) {
  final out = <DateTime>[];
  for (var i = maxDays; i >= 1; i--) {
    final day = addDays(dateOnly(today), -i);
    if (stored[dayKey(day)] != UsageSnapshotSource.android) out.add(day);
  }
  return out;
}

/// One day on a chart. [total] is null when no data was stored for the day,
/// which is different from a day with zero usage.
class DayPoint {
  const DayPoint(this.day, this.total);
  final DateTime day;
  final Duration? total;
}

/// Every day from [from] to [to] inclusive, with a total where one is stored.
List<DayPoint> dailySeries(List<UsageDay> days, DateTime from, DateTime to) {
  final byDay = {for (final d in days) dayKey(d.day): d.total};
  final out = <DayPoint>[];
  var cursor = dateOnly(from);
  final last = dateOnly(to);
  while (!cursor.isAfter(last)) {
    out.add(DayPoint(cursor, byDay[dayKey(cursor)]));
    cursor = addDays(cursor, 1);
  }
  return out;
}

/// A week or month of history. Averages use only days that have data, so a
/// short history is not dragged down by days that were never recorded.
class PeriodPoint {
  const PeriodPoint({
    required this.start,
    required this.end,
    required this.total,
    required this.daysWithData,
  });

  final DateTime start;

  /// Last day of the period that counts (today for the current one).
  final DateTime end;
  final Duration total;
  final int daysWithData;

  Duration? get averagePerDay =>
      daysWithData == 0 ? null : total ~/ daysWithData;
}

PeriodPoint _period(List<UsageDay> days, DateTime start, DateTime end) {
  var total = Duration.zero;
  var count = 0;
  for (final d in days) {
    if (d.day.isBefore(start) || d.day.isAfter(end)) continue;
    total += d.total;
    count++;
  }
  return PeriodPoint(start: start, end: end, total: total, daysWithData: count);
}

/// The last [weeks] weeks, Monday to Sunday, oldest first. The current week
/// ends today.
List<PeriodPoint> weeklySeries(
  List<UsageDay> days,
  DateTime today, {
  int weeks = 8,
}) {
  final thisMonday = mondayOf(today);
  return [
    for (var i = weeks - 1; i >= 0; i--)
      () {
        final start = addDays(thisMonday, -7 * i);
        final end = i == 0 ? dateOnly(today) : addDays(start, 6);
        return _period(days, start, end);
      }(),
  ];
}

/// The last [months] calendar months, oldest first. The current month ends
/// today.
List<PeriodPoint> monthlySeries(
  List<UsageDay> days,
  DateTime today, {
  int months = 6,
}) {
  return [
    for (var i = months - 1; i >= 0; i--)
      () {
        final start = DateTime(today.year, today.month - i, 1);
        final end = i == 0
            ? dateOnly(today)
            : DateTime(today.year, today.month - i + 1, 0);
        return _period(days, start, end);
      }(),
  ];
}

/// One app across two periods. Figures are per day with data, so periods of
/// different length or coverage compare fairly.
class AppComparison {
  const AppComparison({
    required this.packageName,
    required this.label,
    required this.current,
    required this.previous,
  });

  final String packageName;
  final String label;

  /// Average per day over the current period.
  final Duration current;

  /// Average per day over the previous period, or null when that period has
  /// no stored data.
  final Duration? previous;

  Duration? get change => previous == null ? null : current - previous!;
}

/// Compares apps over [from]..[to] against [previousFrom]..[previousTo].
/// Sorted by current usage, largest first.
List<AppComparison> compareApps(
  List<UsageDay> days, {
  required DateTime from,
  required DateTime to,
  required DateTime previousFrom,
  required DateTime previousTo,
}) {
  Map<String, Duration> sum(
    DateTime a,
    DateTime b,
    Map<String, String> labels,
  ) {
    final totals = <String, Duration>{};
    for (final d in days) {
      if (d.day.isBefore(a) || d.day.isAfter(b)) continue;
      for (final app in d.apps) {
        totals[app.packageName] =
            (totals[app.packageName] ?? Duration.zero) + app.foreground;
        labels[app.packageName] = app.label;
      }
    }
    return totals;
  }

  int count(DateTime a, DateTime b) =>
      days.where((d) => !d.day.isBefore(a) && !d.day.isAfter(b)).length;

  final labels = <String, String>{};
  final cur = sum(dateOnly(from), dateOnly(to), labels);
  final prev = sum(dateOnly(previousFrom), dateOnly(previousTo), labels);
  final curDays = count(dateOnly(from), dateOnly(to));
  final prevDays = count(dateOnly(previousFrom), dateOnly(previousTo));

  final out = [
    for (final pkg in cur.keys)
      AppComparison(
        packageName: pkg,
        label: labels[pkg] ?? pkg,
        current: curDays == 0 ? Duration.zero : cur[pkg]! ~/ curDays,
        previous: prevDays == 0
            ? null
            : (prev[pkg] ?? Duration.zero) ~/ prevDays,
      ),
  ]..sort((a, b) => b.current.compareTo(a.current));
  return out;
}

/// Total foreground time per app over the days given, most used first.
List<AppUsage> topApps(List<UsageDay> days) {
  final totals = <String, Duration>{};
  final opens = <String, int>{};
  final labels = <String, String>{};
  for (final d in days) {
    for (final a in d.apps) {
      totals[a.packageName] =
          (totals[a.packageName] ?? Duration.zero) + a.foreground;
      opens[a.packageName] = (opens[a.packageName] ?? 0) + a.opens;
      labels[a.packageName] = a.label;
    }
  }
  return [
    for (final e in totals.entries)
      AppUsage(
        packageName: e.key,
        label: labels[e.key] ?? e.key,
        foreground: e.value,
        opens: opens[e.key] ?? 0,
      ),
  ]..sort((a, b) => b.foreground.compareTo(a.foreground));
}

enum GoalStatus { under, near, reached }

/// Where today's usage stands against a target.
class GoalProgress {
  const GoalProgress({required this.used, required this.target});

  /// Within this share of the target counts as "near".
  static const nearShare = 0.8;

  final Duration used;
  final Duration target;

  /// 0 to 1 for a progress bar. A zero target reads as reached.
  double get fraction => target <= Duration.zero
      ? 1
      : (used.inMilliseconds / target.inMilliseconds).clamp(0.0, 1.0);

  GoalStatus get status {
    if (used >= target) return GoalStatus.reached;
    if (used.inMilliseconds >= target.inMilliseconds * nearShare) {
      return GoalStatus.near;
    }
    return GoalStatus.under;
  }

  /// Time left before the target, or zero once reached.
  Duration get remaining => used >= target ? Duration.zero : target - used;

  /// Time past the target, or zero.
  Duration get over => used > target ? used - target : Duration.zero;
}

/// Today's progress for [goal]: the day total, or the one app.
GoalProgress goalProgressFor(UsageGoal goal, ScreenTimeDailySummary today) {
  final used = goal.isTotal
      ? today.total
      : today.apps
                .where((a) => a.packageName == goal.packageName)
                .firstOrNull
                ?.foreground ??
            Duration.zero;
  return GoalProgress(used: used, target: goal.target);
}

/// Whether Android's aggregate differs enough from our event-based total to
/// mention. Both are approximate, so small gaps are normal.
bool aggregateDiffers(Duration eventTotal, Duration? aggregate) {
  if (aggregate == null) return false;
  final diff = (eventTotal - aggregate).abs();
  final base = eventTotal > aggregate ? eventTotal : aggregate;
  return diff >= const Duration(minutes: 5) &&
      diff.inMilliseconds > base.inMilliseconds * 0.1;
}
