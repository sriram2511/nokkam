import '../../core/utils/date_utils.dart';
import '../models/habit.dart';

/// Whether [habit] is expected on [day]: the day is on or after the start date
/// and its weekday is selected. This is the single definition of a scheduled
/// day. Dashboard lists, streaks, percentages and insights all use it.
///
/// It says nothing about paused or archived state. See [Habit.isListed].
bool isScheduled(Habit habit, DateTime day) {
  final d = dateOnly(day);
  final start = habit.startDate;
  if (start != null && d.isBefore(dateOnly(start))) return false;
  return maskIncludes(habit.weekdayMask, d.weekday);
}

/// Results for one habit up to and including `today`.
class HabitStats {
  const HabitStats({
    required this.currentStreak,
    required this.longestStreak,
    required this.scheduledDays,
    required this.completedDays,
    required this.missedDays,
  });

  static const empty = HabitStats(
    currentStreak: 0,
    longestStreak: 0,
    scheduledDays: 0,
    completedDays: 0,
    missedDays: [],
  );

  /// Consecutive completed scheduled days ending today, or yesterday's
  /// scheduled day when today is still pending.
  final int currentStreak;
  final int longestStreak;

  /// Scheduled days from the start through today.
  final int scheduledDays;

  /// Completed scheduled days. Completions on unscheduled days are ignored.
  final int completedDays;

  /// Scheduled days before today with no completion, oldest first.
  final List<DateTime> missedDays;

  /// 0..1. Zero when nothing has been scheduled yet.
  double get completionRate =>
      scheduledDays == 0 ? 0 : completedDays / scheduledDays;

  int get completionPercent => (completionRate * 100).round();
}

/// Computes streaks and completion for [habit].
///
/// - Only scheduled days count. Unscheduled days neither break nor extend a
///   streak, and a completion on one is ignored.
/// - Today is pending until completed. It never breaks the current streak.
/// - The percentage is completed scheduled days over scheduled days from the
///   start date through today.
/// - With no start date, counting begins at the earliest completion.
HabitStats calculateHabitStats({
  required Habit habit,
  required Iterable<DateTime> completions,
  required DateTime today,
}) {
  final t = dateOnly(today);
  final done = {for (final c in completions) dateOnly(c)};

  var start = habit.startDate == null ? null : dateOnly(habit.startDate!);
  if (start == null && done.isNotEmpty) {
    start = done.reduce((a, b) => a.isBefore(b) ? a : b);
  }
  if (start == null || start.isAfter(t)) return HabitStats.empty;

  final scheduled = <DateTime>[];
  for (var d = start; !d.isAfter(t); d = addDays(d, 1)) {
    if (isScheduled(habit, d)) scheduled.add(d);
  }
  if (scheduled.isEmpty) return HabitStats.empty;

  var longest = 0;
  var run = 0;
  var completed = 0;
  final missed = <DateTime>[];
  for (final d in scheduled) {
    if (done.contains(d)) {
      completed++;
      run++;
      if (run > longest) longest = run;
    } else {
      run = 0;
      if (d != t) missed.add(d);
    }
  }

  var current = 0;
  for (var i = scheduled.length - 1; i >= 0; i--) {
    final d = scheduled[i];
    if (done.contains(d)) {
      current++;
    } else if (d == t) {
      continue; // Today is still pending.
    } else {
      break;
    }
  }

  return HabitStats(
    currentStreak: current,
    longestStreak: longest,
    scheduledDays: scheduled.length,
    completedDays: completed,
    missedDays: missed,
  );
}

/// Habits scheduled and completed on one day.
class HabitDayCount {
  const HabitDayCount({
    required this.day,
    required this.scheduled,
    required this.completed,
  });

  final DateTime day;
  final int scheduled;
  final int completed;
}

/// Per-day counts for [habits] from [from] to [to], oldest first. Days with
/// nothing scheduled are left out. Uses [isScheduled], like every other habit
/// figure, and ignores completions on unscheduled days.
List<HabitDayCount> habitDayCounts({
  required Iterable<Habit> habits,
  required Map<int, Set<DateTime>> completions,
  required DateTime from,
  required DateTime to,
}) {
  final done = {
    for (final h in habits)
      h.id: {
        for (final d in completions[h.id] ?? const <DateTime>{}) dateOnly(d),
      },
  };
  final out = <HabitDayCount>[];
  for (var d = dateOnly(from); !d.isAfter(to); d = addDays(d, 1)) {
    var scheduled = 0;
    var completed = 0;
    for (final h in habits) {
      if (!isScheduled(h, d)) continue;
      scheduled++;
      if (done[h.id]!.contains(d)) completed++;
    }
    if (scheduled > 0) {
      out.add(
        HabitDayCount(day: d, scheduled: scheduled, completed: completed),
      );
    }
  }
  return out;
}

/// [calculateHabitStats] limited to [from, to]: counting starts at the later
/// of the habit's start date and [from], and ends at [to]. Gives the longest
/// streak inside a period.
HabitStats calculateHabitStatsInWindow({
  required Habit habit,
  required Iterable<DateTime> completions,
  required DateTime from,
  required DateTime to,
}) {
  final start = habit.startDate == null ? null : dateOnly(habit.startDate!);
  final windowStart = dateOnly(from);
  final clipped = Habit(
    id: habit.id,
    name: habit.name,
    category: habit.category,
    weekdayMask: habit.weekdayMask,
    // Without a start date, counting begins at the first completion inside
    // the window.
    startDate: start == null
        ? null
        : (start.isAfter(windowStart) ? start : windowStart),
  );
  return calculateHabitStats(
    habit: clipped,
    completions: [
      for (final c in completions)
        if (!dateOnly(c).isBefore(windowStart) && !dateOnly(c).isAfter(to))
          dateOnly(c),
    ],
    today: to,
  );
}
