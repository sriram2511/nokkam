import '../../core/utils/date_utils.dart';
import '../models/personal_goal.dart';
import '../models/priority.dart';
import '../models/routine.dart';

// -- Priorities -------------------------------------------------------------

/// A priority is overdue when it is not completed and either its planned day
/// or its due date is before [today]. Priorities never roll over by
/// themselves, so an overdue one stays on its original day until edited.
bool isPriorityOverdue(Priority p, DateTime today) {
  if (p.isCompleted) return false;
  final t = dateOnly(today);
  if (dateOnly(p.date).isBefore(t)) return true;
  final due = p.dueDate;
  return due != null && dateOnly(due).isBefore(t);
}

/// Open items first, then higher level, then the planned day, then creation
/// order.
int comparePriorities(Priority a, Priority b) {
  if (a.isCompleted != b.isCompleted) return a.isCompleted ? 1 : -1;
  final byLevel = b.level.weight.compareTo(a.level.weight);
  if (byLevel != 0) return byLevel;
  final byDate = a.date.compareTo(b.date);
  if (byDate != 0) return byDate;
  return a.id.compareTo(b.id);
}

/// An error message when [due] is before [planned], otherwise null.
String? validateDueDate({required DateTime planned, DateTime? due}) {
  if (due == null) return null;
  if (dateOnly(due).isBefore(dateOnly(planned))) {
    return 'Due date cannot be before the planned day';
  }
  return null;
}

// -- Goals ------------------------------------------------------------------

/// An error message when [percent] is not a whole number from 0 to 100.
String? validateGoalProgress(int? percent) {
  if (percent == null) return 'Enter a whole number from 0 to 100';
  if (percent < 0 || percent > 100) return 'Progress must be 0 to 100';
  return null;
}

/// Progress for a goal, 0..100. Completed over total milestones when there
/// are milestones, otherwise the manual value clamped to 0..100.
int goalProgressPercent(PersonalGoal goal) {
  final ms = goal.milestones;
  if (ms.isNotEmpty) {
    final done = ms.where((m) => m.isCompleted).length;
    return (done / ms.length * 100).round();
  }
  return goal.manualProgress.clamp(0, 100);
}

bool isGoalAchieved(PersonalGoal goal) => goalProgressPercent(goal) >= 100;

/// Past its target date and not yet achieved.
bool isGoalOverdue(PersonalGoal goal, DateTime today) {
  final target = goal.targetDate;
  if (target == null || isGoalAchieved(goal)) return false;
  return dateOnly(target).isBefore(dateOnly(today));
}

// -- Routines ---------------------------------------------------------------

/// How much of a routine was done on one day.
class RoutineDayRate {
  const RoutineDayRate({
    required this.day,
    required this.completed,
    required this.total,
  });

  final DateTime day;
  final int completed;
  final int total;

  bool get isComplete => total > 0 && completed == total;
  double get fraction => total == 0 ? 0 : completed / total;
}

/// Completion per day from [from] to [to] inclusive, oldest first.
///
/// Only steps in [activeStepIds] count, so removing a step never rewrites
/// the meaning of a day it was not part of. Its stored completions remain.
List<RoutineDayRate> routineHistory({
  required Set<int> activeStepIds,
  required Iterable<RoutineStepCompletion> completions,
  required DateTime from,
  required DateTime to,
}) {
  final byDay = <DateTime, Set<int>>{};
  for (final c in completions) {
    if (activeStepIds.contains(c.stepId)) {
      byDay.putIfAbsent(dateOnly(c.date), () => {}).add(c.stepId);
    }
  }
  final out = <RoutineDayRate>[];
  for (var d = dateOnly(from); !d.isAfter(dateOnly(to)); d = addDays(d, 1)) {
    out.add(
      RoutineDayRate(
        day: d,
        completed: byDay[d]?.length ?? 0,
        total: activeStepIds.length,
      ),
    );
  }
  return out;
}
