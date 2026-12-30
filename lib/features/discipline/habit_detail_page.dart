import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/date_utils.dart';
import '../../data/providers.dart';
import '../../domain/models/habit.dart';
import '../../domain/services/habit_stats.dart';
import '../dashboard/providers/dashboard_providers.dart';
import '../dashboard/widgets/dashboard_primitives.dart';
import '../health/widgets/health_common.dart';
import 'habit_form_sheet.dart';
import 'providers/discipline_providers.dart';
import 'widgets/discipline_common.dart';

/// One habit: schedule, streaks, completion rate and a five-week history.
/// Tapping a scheduled day in the history completes or clears it.
class HabitDetailPage extends ConsumerWidget {
  const HabitDetailPage({super.key, required this.habitId});

  final int habitId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final habits = ref.watch(allHabitsProvider);
    final completions = ref.watch(habitCompletionsProvider);
    final today = ref.watch(todayProvider);
    final habit = habits.value?.where((h) => h.id == habitId).firstOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Text(habit?.name ?? 'Habit'),
        shape: Border(bottom: BorderSide(color: p.border)),
        actions: [
          if (habit != null)
            IconButton(
              tooltip: 'Edit habit',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => showHabitFormSheet(context, habit: habit),
            ),
        ],
      ),
      body: DisciplineScroll(
        children: [
          AsyncSection<List<Habit>>(
            value: habits,
            onRetry: () => ref.invalidate(allHabitsProvider),
            builder: (_) {
              final h = habit;
              if (h == null) {
                return const EmptyHint(message: 'This habit no longer exists.');
              }
              final done = completions.value?[h.id] ?? const <DateTime>{};
              final stats = calculateHabitStats(
                habit: h,
                completions: done,
                today: today,
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Header(habit: h, today: today),
                  const SizedBox(height: AppSpacing.md),
                  _StatsCard(stats: stats),
                  const SizedBox(height: AppSpacing.md),
                  _HistoryCard(habit: h, done: done, today: today),
                  if (stats.missedDays.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.md),
                    _MissedCard(missed: stats.missedDays, today: today),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.habit, required this.today});

  final Habit habit;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final start = habit.startDate;
    return HealthCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              TagLabel(describeSchedule(habit.weekdayMask)),
              TagLabel(habit.category.label),
              if (habit.isArchived)
                const TagLabel('Archived')
              else if (!habit.isActive)
                const TagLabel('Paused'),
            ],
          ),
          if (habit.description != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(habit.description!, style: text.bodyMedium),
          ],
          if (start != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Started ${formatShortDate(start, today: today)}',
              style: text.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _StatsCard extends StatelessWidget {
  const _StatsCard({required this.stats});

  final HabitStats stats;

  @override
  Widget build(BuildContext context) {
    return HealthCard(
      title: 'Consistency',
      child: Column(
        children: [
          Row(
            children: [
              _Stat('Current streak', '${stats.currentStreak}'),
              _Stat('Longest streak', '${stats.longestStreak}'),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              _Stat(
                'Completion',
                stats.scheduledDays == 0 ? '--' : '${stats.completionPercent}%',
              ),
              _Stat('Missed days', '${stats.missedDays.length}'),
            ],
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: text.headlineSmall),
          Text(label, style: text.bodySmall),
        ],
      ),
    );
  }
}

class _HistoryCard extends ConsumerWidget {
  const _HistoryCard({
    required this.habit,
    required this.done,
    required this.today,
  });

  static const _weeks = 5;

  final Habit habit;
  final Set<DateTime> done;
  final DateTime today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final first = addDays(mondayOf(today), -7 * (_weeks - 1));
    final doneDays = {for (final d in done) dateOnly(d)};
    final text = Theme.of(context).textTheme;

    return HealthCard(
      title: 'History',
      child: Column(
        children: [
          Row(
            children: [
              for (var d = 1; d <= 7; d++)
                Expanded(
                  child: Center(
                    child: Text(
                      shortWeekdayName(d).substring(0, 1),
                      style: text.labelMedium,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          for (var w = 0; w < _weeks; w++)
            Row(
              children: [
                for (var d = 0; d < 7; d++)
                  Expanded(
                    child: _DayCell(
                      day: addDays(first, w * 7 + d),
                      habit: habit,
                      completed: doneDays.contains(addDays(first, w * 7 + d)),
                      today: today,
                      onToggle: (day, value) => runGuarded(
                        context,
                        () => ref
                            .read(habitRepositoryProvider)
                            .setCompleted(habit.id, day, completed: value),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.habit,
    required this.completed,
    required this.today,
    required this.onToggle,
  });

  final DateTime day;
  final Habit habit;
  final bool completed;
  final DateTime today;
  final void Function(DateTime day, bool value) onToggle;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final future = day.isAfter(today);
    final scheduled = !future && isScheduled(habit, day);
    final isToday = day == today;
    final label = formatShortDate(day);

    final Color fill;
    final Color border;
    final Color fg;
    if (future) {
      fill = Colors.transparent;
      border = Colors.transparent;
      fg = p.textSecondary.withValues(alpha: 0.4);
    } else if (!scheduled) {
      fill = p.muted;
      border = Colors.transparent;
      fg = p.textSecondary.withValues(alpha: 0.6);
    } else if (completed) {
      fill = p.primary;
      border = p.primary;
      fg = p.onPrimary;
    } else {
      fill = Colors.transparent;
      border = isToday ? p.primary : p.border;
      fg = p.textPrimary;
    }

    final state = future
        ? 'upcoming'
        : !scheduled
        ? 'not scheduled'
        : completed
        ? 'completed'
        : isToday
        ? 'pending'
        : 'missed';

    return Semantics(
      button: scheduled,
      label: '$label, $state',
      excludeSemantics: true,
      child: InkWell(
        onTap: scheduled ? () => onToggle(day, !completed) : null,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: SizedBox(
          height: 44,
          child: Center(
            child: Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: fill,
                shape: BoxShape.circle,
                border: Border.all(color: border),
              ),
              child: Text(
                '${day.day}',
                style: text.labelMedium?.copyWith(color: fg),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MissedCard extends StatelessWidget {
  const _MissedCard({required this.missed, required this.today});

  final List<DateTime> missed;
  final DateTime today;

  static const _shown = 5;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final recent = missed.reversed.take(_shown).toList();
    return HealthCard(
      title: 'Recently missed',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final d in recent)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(formatLongDate(d), style: text.bodyMedium),
            ),
          if (missed.length > _shown)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                '+${missed.length - _shown} earlier',
                style: text.bodySmall,
              ),
            ),
        ],
      ),
    );
  }
}
