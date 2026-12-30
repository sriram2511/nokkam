import 'package:flutter_test/flutter_test.dart';
import 'package:nokkam/core/utils/date_utils.dart';
import 'package:nokkam/domain/models/habit.dart';
import 'package:nokkam/domain/models/personal_goal.dart';
import 'package:nokkam/domain/models/priority.dart';
import 'package:nokkam/domain/models/routine.dart';
import 'package:nokkam/domain/services/discipline_insights.dart';
import 'package:nokkam/domain/services/discipline_rules.dart';
import 'package:nokkam/domain/services/habit_stats.dart';

// 2025-01-13 is a Monday.
final mon = DateTime(2025, 1, 13);
DateTime day(int d) => DateTime(2025, 1, d);

/// Mon, Wed, Fri.
final monWedFri = maskFromWeekdays([1, 3, 5]);

Habit habit({
  int id = 1,
  int mask = allWeekdays,
  DateTime? start,
  bool active = true,
  bool archived = false,
}) => Habit(
  id: id,
  name: 'Habit $id',
  weekdayMask: mask,
  startDate: start,
  isActive: active,
  isArchived: archived,
);

Priority priority(
  int id,
  DateTime date, {
  bool done = false,
  DateTime? due,
  PriorityLevel level = PriorityLevel.medium,
}) => Priority(
  id: id,
  title: 'P$id',
  category: PriorityCategory.work,
  isCompleted: done,
  date: date,
  dueDate: due,
  level: level,
);

void main() {
  group('weekday masks', () {
    test('monday is bit 0 and sunday is bit 6', () {
      expect(weekdayBit(DateTime.monday), 1);
      expect(weekdayBit(DateTime.sunday), 64);
      expect(maskFromWeekdays([1, 2, 3, 4, 5, 6, 7]), allWeekdays);
    });

    test('round trip and validation', () {
      expect(weekdaysFromMask(monWedFri), [1, 3, 5]);
      expect(isValidWeekdayMask(0), isFalse);
      expect(isValidWeekdayMask(128), isFalse);
      expect(isValidWeekdayMask(allWeekdays), isTrue);
    });

    test('describes common schedules', () {
      expect(describeSchedule(allWeekdays), 'Every day');
      expect(describeSchedule(maskFromWeekdays([1, 2, 3, 4, 5])), 'Weekdays');
      expect(describeSchedule(maskFromWeekdays([6, 7])), 'Weekends');
      expect(describeSchedule(monWedFri), 'Mon, Wed, Fri');
    });
  });

  group('isScheduled', () {
    test('follows the selected weekdays', () {
      final h = habit(mask: monWedFri);
      expect(isScheduled(h, day(13)), isTrue); // Mon
      expect(isScheduled(h, day(14)), isFalse); // Tue
      expect(isScheduled(h, day(15)), isTrue); // Wed
      expect(isScheduled(h, day(19)), isFalse); // Sun
    });

    test('is false before the start date and true on it', () {
      final h = habit(start: day(15));
      expect(isScheduled(h, day(14)), isFalse);
      expect(isScheduled(h, day(15)), isTrue);
      expect(isScheduled(h, day(16)), isTrue);
    });

    test('ignores the time of day', () {
      final h = habit(start: DateTime(2025, 1, 15, 18));
      expect(isScheduled(h, DateTime(2025, 1, 15, 0, 5)), isTrue);
    });

    test('a null start date means every past day counts', () {
      expect(isScheduled(habit(), DateTime(2000, 1, 1)), isTrue);
    });
  });

  group('habit stats', () {
    test('daily habit: streak, longest streak and percentage', () {
      // Mon-Wed done, Thu missed, Fri-Sat done, today is Sun and pending.
      final stats = calculateHabitStats(
        habit: habit(start: mon),
        completions: [day(13), day(14), day(15), day(17), day(18)],
        today: day(19),
      );
      expect(stats.scheduledDays, 7);
      expect(stats.completedDays, 5);
      expect(stats.completionPercent, 71);
      expect(stats.longestStreak, 3);
      expect(stats.currentStreak, 2, reason: 'Fri and Sat; Sun is pending');
      expect(stats.missedDays, [day(16)]);
    });

    test('today pending does not break the streak', () {
      final stats = calculateHabitStats(
        habit: habit(start: mon),
        completions: [day(13), day(14), day(15)],
        today: day(16),
      );
      expect(stats.currentStreak, 3);
      expect(stats.missedDays, isEmpty);
    });

    test('completing today extends the streak', () {
      final stats = calculateHabitStats(
        habit: habit(start: mon),
        completions: [day(13), day(14), day(15), day(16)],
        today: day(16),
      );
      expect(stats.currentStreak, 4);
    });

    test('a missed past day resets the current streak to zero', () {
      final stats = calculateHabitStats(
        habit: habit(start: mon),
        completions: [day(13), day(14)],
        today: day(17), // Wed, Thu... missed 15 and 16
      );
      expect(stats.currentStreak, 0);
      expect(stats.longestStreak, 2);
    });

    test('unscheduled days neither break nor extend a streak', () {
      // Mon/Wed/Fri habit, all three done. Tue and Thu are skipped over.
      final stats = calculateHabitStats(
        habit: habit(mask: monWedFri, start: mon),
        completions: [day(13), day(15), day(17)],
        today: day(18), // Saturday, not scheduled
      );
      expect(stats.currentStreak, 3);
      expect(stats.longestStreak, 3);
      expect(stats.scheduledDays, 3);
      expect(stats.completionPercent, 100);
    });

    test('a completion on an unscheduled day is ignored', () {
      final stats = calculateHabitStats(
        habit: habit(mask: monWedFri, start: mon),
        completions: [day(13), day(14), day(15)], // Tuesday is extra
        today: day(15),
      );
      expect(stats.completedDays, 2);
      expect(stats.scheduledDays, 2);
      expect(stats.currentStreak, 2);
    });

    test('percentage counts scheduled days from the start through today', () {
      final stats = calculateHabitStats(
        habit: habit(mask: monWedFri, start: mon),
        completions: [day(13)],
        today: day(17), // Mon, Wed, Fri scheduled; Fri is today and pending
      );
      expect(stats.scheduledDays, 3);
      expect(stats.completedDays, 1);
      expect(stats.completionPercent, 33);
      expect(stats.missedDays, [day(15)]);
    });

    test('days before the start date are not counted', () {
      final stats = calculateHabitStats(
        habit: habit(start: day(15)),
        completions: [day(10)], // Before the start, ignored
        today: day(16),
      );
      expect(stats.scheduledDays, 2);
      expect(stats.completedDays, 0);
    });

    test('a start date in the future gives empty stats', () {
      final stats = calculateHabitStats(
        habit: habit(start: day(20)),
        completions: const [],
        today: day(16),
      );
      expect(stats.scheduledDays, 0);
      expect(stats.completionRate, 0);
      expect(stats.currentStreak, 0);
    });

    test('with no start date, counting begins at the first completion', () {
      final stats = calculateHabitStats(
        habit: habit(),
        completions: [day(14), day(15)],
        today: day(16),
      );
      expect(stats.scheduledDays, 3);
      expect(stats.completedDays, 2);
    });

    test('no start date and no completions is empty, not an error', () {
      final stats = calculateHabitStats(
        habit: habit(),
        completions: const [],
        today: day(16),
      );
      expect(stats.scheduledDays, 0);
    });

    test('the streak survives a month boundary and DST-length days', () {
      final stats = calculateHabitStats(
        habit: habit(start: DateTime(2025, 3, 28)),
        completions: [
          for (var i = 0; i < 5; i++) addDays(DateTime(2025, 3, 28), i),
        ],
        today: DateTime(2025, 4, 1),
      );
      expect(stats.currentStreak, 5);
    });
  });

  group('priority rules', () {
    final today = day(15);

    test('open and planned for a past day is overdue', () {
      expect(isPriorityOverdue(priority(1, day(14)), today), isTrue);
    });

    test('planned for today or later is not overdue', () {
      expect(isPriorityOverdue(priority(1, day(15)), today), isFalse);
      expect(isPriorityOverdue(priority(1, day(16)), today), isFalse);
    });

    test('completed is never overdue', () {
      expect(
        isPriorityOverdue(priority(1, day(10), done: true), today),
        isFalse,
      );
    });

    test('a past due date makes a current priority overdue', () {
      expect(
        isPriorityOverdue(priority(1, day(15), due: day(14)), today),
        isTrue,
      );
      expect(
        isPriorityOverdue(priority(1, day(15), due: day(15)), today),
        isFalse,
      );
    });

    test('due date validation', () {
      expect(validateDueDate(planned: day(15)), isNull);
      expect(validateDueDate(planned: day(15), due: day(15)), isNull);
      expect(validateDueDate(planned: day(15), due: day(14)), isNotNull);
    });

    test('sorts open first, then level, then day, then id', () {
      final list = [
        priority(1, day(15), done: true, level: PriorityLevel.high),
        priority(2, day(15), level: PriorityLevel.low),
        priority(3, day(15), level: PriorityLevel.high),
        priority(4, day(14), level: PriorityLevel.high),
      ]..sort(comparePriorities);
      expect(list.map((p) => p.id), [4, 3, 2, 1]);
    });
  });

  group('goal progress', () {
    GoalMilestone ms(int id, bool done) => GoalMilestone(
      id: id,
      goalId: 1,
      title: 'M$id',
      isCompleted: done,
      sortOrder: id,
    );

    test('uses completed over total milestones when there are any', () {
      final g = PersonalGoal(
        id: 1,
        title: 'G',
        manualProgress: 90, // Ignored while milestones exist
        milestones: [ms(1, true), ms(2, false), ms(3, false)],
      );
      expect(goalProgressPercent(g), 33);
    });

    test('is 100 when every milestone is done', () {
      final g = PersonalGoal(
        id: 1,
        title: 'G',
        milestones: [ms(1, true), ms(2, true)],
      );
      expect(goalProgressPercent(g), 100);
      expect(isGoalAchieved(g), isTrue);
    });

    test('uses the manual value when there are no milestones', () {
      expect(
        goalProgressPercent(
          const PersonalGoal(id: 1, title: 'G', manualProgress: 40),
        ),
        40,
      );
    });

    test('clamps an out of range stored value', () {
      expect(
        goalProgressPercent(
          const PersonalGoal(id: 1, title: 'G', manualProgress: 140),
        ),
        100,
      );
      expect(
        goalProgressPercent(
          const PersonalGoal(id: 1, title: 'G', manualProgress: -5),
        ),
        0,
      );
    });

    test('validates manual progress from 0 to 100', () {
      expect(validateGoalProgress(0), isNull);
      expect(validateGoalProgress(100), isNull);
      expect(validateGoalProgress(-1), isNotNull);
      expect(validateGoalProgress(101), isNotNull);
      expect(validateGoalProgress(null), isNotNull);
    });

    test('is overdue only when past the target and not achieved', () {
      final today = day(15);
      expect(
        isGoalOverdue(
          PersonalGoal(id: 1, title: 'G', targetDate: day(14)),
          today,
        ),
        isTrue,
      );
      expect(
        isGoalOverdue(
          PersonalGoal(id: 1, title: 'G', targetDate: day(15)),
          today,
        ),
        isFalse,
      );
      expect(
        isGoalOverdue(
          PersonalGoal(
            id: 1,
            title: 'G',
            targetDate: day(1),
            manualProgress: 100,
          ),
          today,
        ),
        isFalse,
      );
      expect(
        isGoalOverdue(const PersonalGoal(id: 1, title: 'G'), today),
        isFalse,
      );
    });
  });

  group('routines', () {
    RoutineStep step(int id) =>
        RoutineStep(id: id, routineId: 1, title: 'S$id', sortOrder: id);

    test('a day with no steps is never complete', () {
      const d = RoutineDay(
        routine: Routine(id: 1, name: 'R', kind: RoutineKind.morning),
        steps: [],
      );
      expect(d.isComplete, isFalse);
      expect(d.fraction, 0);
    });

    test('completion and fraction', () {
      final d = RoutineDay(
        routine: const Routine(id: 1, name: 'R', kind: RoutineKind.morning),
        steps: [
          RoutineStepEntry(step: step(1), completed: true),
          RoutineStepEntry(step: step(2), completed: false),
        ],
      );
      expect(d.completedCount, 1);
      expect(d.fraction, 0.5);
      expect(d.isComplete, isFalse);
    });

    test('history is per day and ignores removed steps', () {
      final rates = routineHistory(
        activeStepIds: {1, 2},
        completions: [
          RoutineStepCompletion(stepId: 1, routineId: 1, date: day(13)),
          RoutineStepCompletion(stepId: 2, routineId: 1, date: day(13)),
          RoutineStepCompletion(stepId: 1, routineId: 1, date: day(14)),
          // Step 9 was removed. Its record is kept but not counted.
          RoutineStepCompletion(stepId: 9, routineId: 1, date: day(14)),
        ],
        from: day(13),
        to: day(15),
      );
      expect(rates.map((r) => r.completed), [2, 1, 0]);
      expect(rates.map((r) => r.total), [2, 2, 2]);
      expect(rates.first.isComplete, isTrue);
      expect(rates[1].isComplete, isFalse);
    });
  });

  group('insights', () {
    // Wednesday 15 January. This week is Mon 13 to Sun 19.
    final today = day(15);

    DisciplineInsights build({
      required List<Habit> habits,
      Map<int, Set<DateTime>> completions = const {},
      List<Priority> priorities = const [],
    }) => buildInsights(
      habits: habits,
      completions: completions,
      priorities: priorities,
      today: today,
    );

    test('weekly summary uses scheduled days up to today', () {
      final i = build(
        habits: [habit(start: DateTime(2024, 12, 1))],
        completions: {
          1: {day(13), day(15)},
        },
      );
      final w = i.thisWeek;
      expect(w.weekStart, day(13));
      expect(w.habitsScheduled, 3); // Mon, Tue, Wed
      expect(w.habitsCompleted, 2);
      expect(w.missedHabitDays, 1); // Tuesday
      expect(w.habitPercent, 67);
    });

    test('unscheduled days are not counted as missed', () {
      final i = build(
        habits: [habit(mask: monWedFri, start: DateTime(2024, 12, 1))],
        completions: {
          1: {day(13), day(15)},
        },
      );
      expect(i.thisWeek.habitsScheduled, 2);
      expect(i.thisWeek.missedHabitDays, 0);
      expect(i.recentMissed.where((m) => m.day.isAfter(day(12))), isEmpty);
    });

    test('paused and archived habits are excluded', () {
      final i = build(
        habits: [
          habit(id: 1, start: day(1)),
          habit(id: 2, start: day(1), active: false),
          habit(id: 3, start: day(1), archived: true),
        ],
      );
      expect(i.consistency.map((c) => c.habit.id), [1]);
    });

    test('has six weeks, oldest first, ending with the current week', () {
      final i = build(habits: [habit(start: DateTime(2024, 11, 1))]);
      expect(i.weeks, hasLength(6));
      expect(i.weeks.last.weekStart, day(13));
      expect(
        i.weeks.first.weekStart,
        day(13).subtract(const Duration(days: 35)),
      );
      expect(i.previousWeek!.weekStart, day(6));
    });

    test('a past week is counted in full', () {
      final i = build(
        habits: [habit(start: DateTime(2024, 12, 1))],
        completions: {
          1: {for (var d = 6; d <= 12; d++) day(d)},
        },
      );
      final last = i.previousWeek!;
      expect(last.habitsScheduled, 7);
      expect(last.habitsCompleted, 7);
      expect(last.missedHabitDays, 0);
    });

    test('lists recent missed days newest first and excludes today', () {
      final i = build(
        habits: [habit(start: day(12))],
        completions: {
          1: {day(13)},
        },
      );
      expect(i.recentMissed.map((m) => m.day), [day(14), day(12)]);
    });

    test('consistency window is 30 days and rate is per habit', () {
      final i = build(
        habits: [habit(start: day(14))],
        completions: {
          1: {day(14)},
        },
      );
      final c = i.consistency.single;
      expect(c.scheduled, 2); // 14 and 15
      expect(c.completed, 1);
      expect(c.percent, 50);
      expect(i.overallPercent, 50);
      expect(i.hasHabitData, isTrue);
    });

    test('priorities are counted in the week they are planned', () {
      final i = build(
        habits: const [],
        priorities: [
          priority(1, day(13), done: true),
          priority(2, day(14)),
          priority(3, day(16)),
          priority(4, day(8), done: true), // Last week
        ],
      );
      expect(i.thisWeek.prioritiesPlanned, 3);
      expect(i.thisWeek.prioritiesCompleted, 1);
      expect(i.previousWeek!.prioritiesPlanned, 1);
      expect(i.hasHabitData, isFalse);
    });

    test('is empty and safe with no data', () {
      final i = build(habits: const []);
      expect(i.hasHabitData, isFalse);
      expect(i.overallPercent, 0);
      expect(i.recentMissed, isEmpty);
      expect(i.thisWeek.habitRate, 0);
    });
  });
}
