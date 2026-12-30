import '../../core/utils/date_utils.dart';
import '../models/habit.dart';
import '../models/priority.dart';
import 'habit_stats.dart';

/// Completion of one habit over a window.
class HabitConsistency {
  const HabitConsistency({
    required this.habit,
    required this.scheduled,
    required this.completed,
    required this.stats,
  });

  final Habit habit;

  /// Scheduled days inside the window.
  final int scheduled;
  final int completed;

  /// Lifetime stats, for streaks.
  final HabitStats stats;

  double get rate => scheduled == 0 ? 0 : completed / scheduled;
  int get percent => (rate * 100).round();
}

/// One scheduled habit day that was not completed.
class MissedHabitDay {
  const MissedHabitDay({required this.habit, required this.day});

  final Habit habit;
  final DateTime day;
}

/// One Monday to Sunday week, counted up to today.
class WeekSummary {
  const WeekSummary({
    required this.weekStart,
    required this.habitsScheduled,
    required this.habitsCompleted,
    required this.missedHabitDays,
    required this.prioritiesPlanned,
    required this.prioritiesCompleted,
  });

  final DateTime weekStart;
  final int habitsScheduled;
  final int habitsCompleted;

  /// Scheduled days before today with no completion.
  final int missedHabitDays;

  /// Priorities planned for any day of the week.
  final int prioritiesPlanned;
  final int prioritiesCompleted;

  DateTime get weekEnd => addDays(weekStart, 6);
  double get habitRate =>
      habitsScheduled == 0 ? 0 : habitsCompleted / habitsScheduled;
  int get habitPercent => (habitRate * 100).round();
}

class DisciplineInsights {
  const DisciplineInsights({
    required this.consistency,
    required this.overallPercent,
    required this.hasHabitData,
    required this.weeks,
    required this.recentMissed,
  });

  /// Per listed habit, over the last [windowDays] days.
  final List<HabitConsistency> consistency;

  /// All listed habits together over the same window.
  final int overallPercent;

  /// False when no listed habit has had a scheduled day yet.
  final bool hasHabitData;

  /// Oldest first. The last entry is the current week.
  final List<WeekSummary> weeks;

  /// Missed habit days in the last [missedDays] days, newest first.
  final List<MissedHabitDay> recentMissed;

  static const windowDays = 30;
  static const missedDays = 14;
  static const weekCount = 6;

  WeekSummary get thisWeek => weeks.last;
  WeekSummary? get previousWeek =>
      weeks.length > 1 ? weeks[weeks.length - 2] : null;
}

/// Builds every Insights figure from the same stored data and the shared
/// [isScheduled] rule. Paused and archived habits are left out.
DisciplineInsights buildInsights({
  required List<Habit> habits,
  required Map<int, Set<DateTime>> completions,
  required List<Priority> priorities,
  required DateTime today,
}) {
  final t = dateOnly(today);
  final listed = habits.where((h) => h.isListed).toList();
  final done = {
    for (final h in listed)
      h.id: {
        for (final d in completions[h.id] ?? const <DateTime>{}) dateOnly(d),
      },
  };

  // Counts scheduled and completed days for one habit inside [from, to].
  ({int scheduled, int completed, List<DateTime> missed}) window(
    Habit h,
    DateTime from,
    DateTime to,
  ) {
    var scheduled = 0;
    var completed = 0;
    final missed = <DateTime>[];
    final last = to.isAfter(t) ? t : to;
    for (var d = dateOnly(from); !d.isAfter(last); d = addDays(d, 1)) {
      if (!isScheduled(h, d)) continue;
      scheduled++;
      if (done[h.id]!.contains(d)) {
        completed++;
      } else if (d != t) {
        missed.add(d);
      }
    }
    return (scheduled: scheduled, completed: completed, missed: missed);
  }

  final windowFrom = addDays(t, -(DisciplineInsights.windowDays - 1));
  var allScheduled = 0;
  var allCompleted = 0;
  final consistency = <HabitConsistency>[];
  for (final h in listed) {
    final w = window(h, windowFrom, t);
    allScheduled += w.scheduled;
    allCompleted += w.completed;
    consistency.add(
      HabitConsistency(
        habit: h,
        scheduled: w.scheduled,
        completed: w.completed,
        stats: calculateHabitStats(
          habit: h,
          completions: done[h.id]!,
          today: t,
        ),
      ),
    );
  }

  final thisMonday = mondayOf(t);
  final weeks = <WeekSummary>[];
  for (var i = DisciplineInsights.weekCount - 1; i >= 0; i--) {
    final start = addDays(thisMonday, -7 * i);
    final end = addDays(start, 6);
    var scheduled = 0;
    var completed = 0;
    var missed = 0;
    for (final h in listed) {
      final w = window(h, start, end);
      scheduled += w.scheduled;
      completed += w.completed;
      missed += w.missed.length;
    }
    final planned = priorities.where((p) {
      final d = dateOnly(p.date);
      return !d.isBefore(start) && !d.isAfter(end);
    });
    weeks.add(
      WeekSummary(
        weekStart: start,
        habitsScheduled: scheduled,
        habitsCompleted: completed,
        missedHabitDays: missed,
        prioritiesPlanned: planned.length,
        prioritiesCompleted: planned.where((p) => p.isCompleted).length,
      ),
    );
  }

  final recentMissed = <MissedHabitDay>[];
  final missedFrom = addDays(t, -(DisciplineInsights.missedDays - 1));
  for (final h in listed) {
    for (final d in window(h, missedFrom, t).missed) {
      recentMissed.add(MissedHabitDay(habit: h, day: d));
    }
  }
  recentMissed.sort((a, b) {
    final byDay = b.day.compareTo(a.day);
    return byDay != 0 ? byDay : a.habit.id.compareTo(b.habit.id);
  });

  return DisciplineInsights(
    consistency: consistency,
    overallPercent: allScheduled == 0
        ? 0
        : (allCompleted / allScheduled * 100).round(),
    hasHabitData: allScheduled > 0,
    weeks: weeks,
    recentMissed: recentMissed,
  );
}
