import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart';
import '../../../domain/models/habit.dart';
import '../../../domain/models/personal_goal.dart';
import '../../../domain/models/priority.dart';
import '../../../domain/models/routine.dart';
import '../../../domain/services/discipline_insights.dart';
import '../../../domain/services/habit_stats.dart';
import '../../dashboard/providers/dashboard_providers.dart';

// Today's habit entries and priorities come from `habitEntriesProvider` and
// `todayPrioritiesProvider`, the same providers the Dashboard uses, so a
// toggle on either screen is one write and one calculation.

/// Every habit, including paused and archived.
final allHabitsProvider = StreamProvider<List<Habit>>(
  (ref) => ref.watch(habitRepositoryProvider).watchHabits(),
);

final habitCompletionsProvider = StreamProvider<Map<int, Set<DateTime>>>(
  (ref) => ref.watch(habitRepositoryProvider).watchCompletions(),
);

/// Stats per habit id, from the shared [calculateHabitStats].
final habitStatsProvider = Provider<AsyncValue<Map<int, HabitStats>>>((ref) {
  final habits = ref.watch(allHabitsProvider);
  final completions = ref.watch(habitCompletionsProvider);
  final today = ref.watch(todayProvider);
  if (habits.hasError) return AsyncError(habits.error!, habits.stackTrace!);
  if (completions.hasError) {
    return AsyncError(completions.error!, completions.stackTrace!);
  }
  final h = habits.value;
  final c = completions.value;
  if (h == null || c == null) return const AsyncLoading();
  return AsyncData({
    for (final habit in h)
      habit.id: calculateHabitStats(
        habit: habit,
        completions: c[habit.id] ?? const {},
        today: today,
      ),
  });
});

final allPrioritiesProvider = StreamProvider<List<Priority>>(
  (ref) => ref.watch(priorityRepositoryProvider).watchAll(),
);

final routinesTodayProvider = StreamProvider<List<RoutineDay>>((ref) {
  final today = ref.watch(todayProvider);
  return ref.watch(routineRepositoryProvider).watchForDay(today);
});

final routineCompletionsProvider = StreamProvider<List<RoutineStepCompletion>>(
  (ref) => ref.watch(routineRepositoryProvider).watchCompletions(),
);

final personalGoalsProvider = StreamProvider<List<PersonalGoal>>(
  (ref) => ref.watch(personalGoalRepositoryProvider).watchGoals(),
);

final insightsProvider = Provider<AsyncValue<DisciplineInsights>>((ref) {
  final habits = ref.watch(allHabitsProvider);
  final completions = ref.watch(habitCompletionsProvider);
  final priorities = ref.watch(allPrioritiesProvider);
  final today = ref.watch(todayProvider);
  for (final a in [habits, completions, priorities]) {
    if (a.hasError) return AsyncError(a.error!, a.stackTrace!);
  }
  final h = habits.value;
  final c = completions.value;
  final p = priorities.value;
  if (h == null || c == null || p == null) return const AsyncLoading();
  return AsyncData(
    buildInsights(habits: h, completions: c, priorities: p, today: today),
  );
});
