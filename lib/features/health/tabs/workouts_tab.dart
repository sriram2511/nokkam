import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/providers.dart';
import '../../../domain/models/workout.dart';
import '../../../domain/services/workout_stats.dart';
import '../../dashboard/providers/dashboard_providers.dart';
import '../../dashboard/widgets/dashboard_primitives.dart';
import '../../shared/sheet_utils.dart';
import '../providers/health_providers.dart';
import '../sheets/workout_sheet.dart';
import '../widgets/health_common.dart';
import 'tab_scroll.dart';

const _icons = {
  WorkoutType.walk: Icons.directions_walk_outlined,
  WorkoutType.run: Icons.directions_run_outlined,
  WorkoutType.cycle: Icons.directions_bike_outlined,
  WorkoutType.strength: Icons.fitness_center_outlined,
  WorkoutType.yoga: Icons.self_improvement_outlined,
  WorkoutType.swim: Icons.pool_outlined,
  WorkoutType.sports: Icons.sports_soccer_outlined,
  WorkoutType.other: Icons.bolt_outlined,
};

/// Workout history and this week's totals.
class WorkoutsTab extends ConsumerStatefulWidget {
  const WorkoutsTab({super.key});

  @override
  ConsumerState<WorkoutsTab> createState() => _WorkoutsTabState();
}

class _WorkoutsTabState extends ConsumerState<WorkoutsTab> {
  int _shown = 10;

  Future<void> _delete(Workout w, DateTime today) async {
    final ok = await confirmDestructive(
      context,
      title: 'Delete workout?',
      message:
          '${w.displayName}, ${w.durationMinutes} min on '
          '${formatShortDate(w.startedAt, today: today)} will be removed.',
      confirmLabel: 'Delete',
    );
    if (!ok || !mounted) return;
    await runGuarded(
      context,
      () => ref.read(workoutRepositoryProvider).deleteWorkout(w.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final workouts = ref.watch(workoutsProvider);
    final today = ref.watch(todayProvider);

    return TabScroll(
      children: [
        AsyncSection<List<Workout>>(
          value: workouts,
          loadingHeight: 160,
          onRetry: () => ref.invalidate(workoutsProvider),
          builder: (list) {
            if (list.isEmpty) {
              return HealthCard(
                title: 'Workouts',
                child: EmptyHint(
                  message: 'No workouts logged yet.',
                  actionLabel: 'Log workout',
                  onAction: () => showWorkoutSheet(context),
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _WeekCard(workouts: list, today: today),
                const SizedBox(height: AppSpacing.md),
                HealthCard(
                  title: 'History',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final w in list.take(_shown))
                        _WorkoutTile(
                          workout: w,
                          today: today,
                          onDelete: () => _delete(w, today),
                        ),
                      if (list.length > _shown)
                        TextButton(
                          onPressed: () => setState(() => _shown += 20),
                          child: const Text('Show more'),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _WeekCard extends StatelessWidget {
  const _WeekCard({required this.workouts, required this.today});

  final List<Workout> workouts;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final c = WorkoutStats.compare(workouts, today);
    final cur = c.current;
    final prev = c.previous;

    String sessions(int n) => '$n ${n == 1 ? 'workout' : 'workouts'}';

    return HealthCard(
      title: 'Last 7 days',
      actionLabel: 'Log workout',
      onAction: () => showWorkoutSheet(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${sessions(cur.count)}, ${formatDuration(Duration(minutes: cur.minutes))}',
            style: text.titleMedium?.copyWith(fontSize: 20),
          ),
          const SizedBox(height: 2),
          Text(
            'Previous 7 days: ${sessions(prev.count)}, '
            '${formatDuration(Duration(minutes: prev.minutes))}',
            style: text.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _WorkoutTile extends StatelessWidget {
  const _WorkoutTile({
    required this.workout,
    required this.today,
    required this.onDelete,
  });

  final Workout workout;
  final DateTime today;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final notes = workout.notes;
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: workout.isManual
                ? () => showWorkoutSheet(context, initial: workout)
                : null,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppSpacing.md,
                horizontal: AppSpacing.xs,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(_icons[workout.type], size: 20, color: p.textSecondary),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${workout.displayName}, '
                          '${formatDuration(Duration(minutes: workout.durationMinutes))}',
                          style: text.bodyLarge,
                        ),
                        if (notes != null && notes.isNotEmpty)
                          Text(
                            notes,
                            style: text.bodySmall,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  SourceBadge(source: workout.source),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    relativeDayLabel(workout.startedAt, today),
                    style: text.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (workout.isManual)
          IconButton(
            tooltip: 'Delete workout',
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline, size: 20),
          )
        else
          const SizedBox(width: 48),
      ],
    );
  }
}
