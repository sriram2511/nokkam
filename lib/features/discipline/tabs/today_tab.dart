import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/providers.dart';
import '../../../domain/models/habit.dart';
import '../../../domain/models/priority.dart';
import '../../../domain/models/routine.dart';
import '../../../domain/services/daily_progress_calculator.dart';
import '../../../domain/services/discipline_rules.dart';
import '../../dashboard/providers/dashboard_providers.dart';
import '../../dashboard/widgets/completable_row.dart';
import '../../dashboard/widgets/dashboard_primitives.dart';
import '../../health/widgets/health_common.dart';
import '../habit_form_sheet.dart';
import '../priority_form_sheet.dart';
import '../providers/discipline_providers.dart';
import '../sheets/routine_form_sheet.dart';
import '../widgets/discipline_common.dart';

/// The daily checklist: scheduled habits, routine steps and priorities, each
/// one tap to complete. Uses the same providers as the Dashboard.
class TodayTab extends ConsumerWidget {
  const TodayTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    return DisciplineScroll(
      children: [
        _Overview(today: today),
        const _HabitsCard(),
        const _RoutinesSection(),
        const _PrioritiesCard(),
      ],
    );
  }
}

class _Overview extends ConsumerWidget {
  const _Overview({required this.today});

  final DateTime today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final progress = ref.watch(dailyProgressProvider);
    final overdue = ref
        .watch(allPrioritiesProvider)
        .maybeWhen(
          data: (all) => all.where((p) => isPriorityOverdue(p, today)).length,
          orElse: () => 0,
        );

    return HealthCard(
      child: AsyncSection<DailyProgress>(
        value: progress,
        onRetry: () => ref.invalidate(habitEntriesProvider),
        loadingHeight: 64,
        builder: (p) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              formatLongDate(today),
              style: text.labelMedium?.copyWith(
                color: context.palette.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              p.isEmpty
                  ? 'Nothing planned today.'
                  : '${p.completed} of ${p.total} done',
              style: text.titleMedium,
            ),
            if (!p.isEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              ThinProgressBar(value: p.fraction),
            ],
            if (overdue > 0) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                overdue == 1
                    ? '1 overdue priority'
                    : '$overdue overdue priorities',
                style: text.bodySmall?.copyWith(color: context.palette.danger),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HabitsCard extends ConsumerWidget {
  const _HabitsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(habitEntriesProvider);
    final habits = ref.watch(allHabitsProvider).value ?? const <Habit>[];
    final stats = ref.watch(habitStatsProvider).value;
    final today = ref.watch(todayProvider);

    return HealthCard(
      title: 'Habits',
      actionLabel: 'Add',
      onAction: () => showHabitFormSheet(context),
      child: AsyncSection<List<HabitEntry>>(
        value: entries,
        onRetry: () => ref.invalidate(habitEntriesProvider),
        builder: (list) {
          if (list.isEmpty) {
            return EmptyHint(
              message: habits.where((h) => !h.isArchived).isEmpty
                  ? 'No habits yet. Add your first habit.'
                  : 'No habits scheduled today.',
            );
          }
          return Column(
            children: [
              for (final e in list)
                CompletableRow(
                  key: ValueKey('today-habit-${e.habit.id}'),
                  title: e.habit.name,
                  completed: e.completed,
                  trailing: StreakBadge(
                    streak: stats?[e.habit.id]?.currentStreak ?? 0,
                  ),
                  onToggle: (v) => runGuarded(
                    context,
                    () => ref
                        .read(habitRepositoryProvider)
                        .setCompleted(e.habit.id, today, completed: v),
                  ),
                  onTap: () => showHabitFormSheet(context, habit: e.habit),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _RoutinesSection extends ConsumerWidget {
  const _RoutinesSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final routines = ref.watch(routinesTodayProvider);
    return AsyncSection<List<RoutineDay>>(
      value: routines,
      onRetry: () => ref.invalidate(routinesTodayProvider),
      builder: (list) {
        if (list.isEmpty) {
          return HealthCard(
            title: 'Routines',
            actionLabel: 'Add',
            onAction: () => showRoutineFormSheet(context),
            child: const EmptyHint(
              message: 'No routines yet. Add a morning or evening routine.',
            ),
          );
        }
        return Column(
          children: [
            for (var i = 0; i < list.length; i++) ...[
              if (i > 0) const SizedBox(height: AppSpacing.md),
              _RoutineCard(day: list[i]),
            ],
          ],
        );
      },
    );
  }
}

class _RoutineCard extends ConsumerWidget {
  const _RoutineCard({required this.day});

  final RoutineDay day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    return HealthCard(
      title: day.routine.name,
      child: day.steps.isEmpty
          ? const EmptyHint(
              message: 'No steps yet. Add steps from the Routines tab.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: Text(
                    day.isComplete
                        ? 'Done for today'
                        : '${day.completedCount} of ${day.total} steps',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ),
                for (final s in day.steps)
                  CompletableRow(
                    key: ValueKey('today-step-${s.step.id}'),
                    title: s.step.title,
                    completed: s.completed,
                    onToggle: (v) => runGuarded(
                      context,
                      () => ref
                          .read(routineRepositoryProvider)
                          .setStepCompleted(s.step.id, today, completed: v),
                    ),
                    onTap: () => runGuarded(
                      context,
                      () => ref
                          .read(routineRepositoryProvider)
                          .setStepCompleted(
                            s.step.id,
                            today,
                            completed: !s.completed,
                          ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _PrioritiesCard extends ConsumerWidget {
  const _PrioritiesCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final todays = ref.watch(todayPrioritiesProvider);
    final all = ref.watch(allPrioritiesProvider);
    final today = ref.watch(todayProvider);

    return HealthCard(
      title: 'Priorities',
      actionLabel: 'Add',
      onAction: () => showPriorityFormSheet(context),
      child: AsyncSection<List<Priority>>(
        value: todays,
        onRetry: () => ref.invalidate(todayPrioritiesProvider),
        builder: (planned) {
          // Overdue items first, then today's remaining ones.
          final overdue = [
            for (final p in all.value ?? const <Priority>[])
              if (isPriorityOverdue(p, today)) p,
          ]..sort(comparePriorities);
          final overdueIds = {for (final p in overdue) p.id};
          final rest = [
            for (final p in planned)
              if (!overdueIds.contains(p.id)) p,
          ]..sort(comparePriorities);
          final rows = [...overdue, ...rest];
          if (rows.isEmpty) {
            return const EmptyHint(message: 'No priorities today.');
          }
          return Column(
            children: [
              for (final p in rows)
                CompletableRow(
                  key: ValueKey('today-priority-${p.id}'),
                  title: p.title,
                  subtitle: _caption(p, today),
                  completed: p.isCompleted,
                  trailing: isPriorityOverdue(p, today)
                      ? const TagLabel('Overdue', emphasis: true)
                      : null,
                  onToggle: (v) => runGuarded(
                    context,
                    () => ref
                        .read(priorityRepositoryProvider)
                        .setCompleted(p.id, completed: v),
                  ),
                  onTap: () => showPriorityFormSheet(context, priority: p),
                ),
            ],
          );
        },
      ),
    );
  }

  String _caption(Priority p, DateTime today) {
    final base = priorityCaption(p, today: today);
    return dateOnly(p.date) == today
        ? base
        : '$base · Planned ${formatShortDate(p.date, today: today)}';
  }
}
