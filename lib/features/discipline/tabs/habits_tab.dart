import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../domain/models/habit.dart';
import '../../../domain/services/habit_stats.dart';
import '../../dashboard/widgets/dashboard_primitives.dart';
import '../../health/widgets/health_common.dart';
import '../habit_detail_page.dart';
import '../habit_form_sheet.dart';
import '../providers/discipline_providers.dart';
import '../widgets/discipline_common.dart';

class HabitsTab extends ConsumerWidget {
  const HabitsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final habits = ref.watch(allHabitsProvider);
    final stats = ref.watch(habitStatsProvider).value;

    return DisciplineScroll(
      children: [
        AsyncSection<List<Habit>>(
          value: habits,
          onRetry: () => ref.invalidate(allHabitsProvider),
          builder: (all) {
            final active = all.where((h) => h.isListed).toList();
            final paused = all
                .where((h) => !h.isActive && !h.isArchived)
                .toList();
            final archived = all.where((h) => h.isArchived).toList();

            if (all.isEmpty) {
              return HealthCard(
                child: EmptyHint(
                  message: 'No habits yet. Start with one you can do daily.',
                  actionLabel: 'Add habit',
                  onAction: () => showHabitFormSheet(context),
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Group(title: 'Active', habits: active, stats: stats),
                if (paused.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  _Group(title: 'Paused', habits: paused, stats: stats),
                ],
                if (archived.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  _ArchivedGroup(habits: archived, stats: stats),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.habits, this.stats});

  final String title;
  final List<Habit> habits;
  final Map<int, HabitStats>? stats;

  @override
  Widget build(BuildContext context) {
    return HealthCard(
      title: title,
      child: habits.isEmpty
          ? const EmptyHint(message: 'None.')
          : Column(
              children: [
                for (final h in habits)
                  HabitTile(habit: h, stats: stats?[h.id]),
              ],
            ),
    );
  }
}

class _ArchivedGroup extends StatelessWidget {
  const _ArchivedGroup({required this.habits, this.stats});

  final List<Habit> habits;
  final Map<int, HabitStats>? stats;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return DashboardCard(
      padding: EdgeInsets.zero,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: const ValueKey('archived-habits'),
          title: Text(
            'Archived (${habits.length})',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          iconColor: p.textSecondary,
          collapsedIconColor: p.textSecondary,
          childrenPadding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.sm,
          ),
          children: [
            for (final h in habits) HabitTile(habit: h, stats: stats?[h.id]),
          ],
        ),
      ),
    );
  }
}

/// One habit: name, schedule, streak and completion rate. Opens its detail.
class HabitTile extends StatelessWidget {
  const HabitTile({super.key, required this.habit, this.stats});

  final Habit habit;
  final HabitStats? stats;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final s = stats;
    final scheduleLine =
        '${describeSchedule(habit.weekdayMask)} · '
        '${habit.category.label}';

    return InkWell(
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => HabitDetailPage(habitId: habit.id)),
      ),
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      habit.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyLarge,
                    ),
                    Text(scheduleLine, style: text.bodySmall),
                  ],
                ),
              ),
              if (!habit.isActive && !habit.isArchived)
                const Padding(
                  padding: EdgeInsets.only(right: AppSpacing.sm),
                  child: TagLabel('Paused'),
                ),
              if (s != null) StreakBadge(streak: s.currentStreak),
              if (s != null && s.scheduledDays > 0)
                Text(
                  '${s.completionPercent}%',
                  style: text.labelMedium?.copyWith(color: p.textSecondary),
                ),
              Icon(Icons.chevron_right, color: p.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}
