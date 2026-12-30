import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/date_utils.dart';
import '../../data/providers.dart';
import '../../domain/models/routine.dart';
import '../../domain/services/discipline_rules.dart';
import '../dashboard/providers/dashboard_providers.dart';
import '../dashboard/widgets/dashboard_primitives.dart';
import '../health/widgets/health_common.dart';
import '../shared/sheet_utils.dart';
import 'providers/discipline_providers.dart';
import 'sheets/routine_form_sheet.dart';
import 'sheets/text_entry_sheet.dart';
import 'widgets/discipline_common.dart';

/// Edit a routine: rename, add, edit, remove and reorder steps, and see the
/// last seven days of completion.
class RoutineDetailPage extends ConsumerWidget {
  const RoutineDetailPage({super.key, required this.routineId});

  final int routineId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final routines = ref.watch(routinesTodayProvider);
    final day = routines.value
        ?.where((d) => d.routine.id == routineId)
        .firstOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Text(day?.routine.name ?? 'Routine'),
        shape: Border(bottom: BorderSide(color: p.border)),
        actions: [
          if (day != null)
            IconButton(
              tooltip: 'Edit routine',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () async {
                await showRoutineFormSheet(context, routine: day.routine);
              },
            ),
        ],
      ),
      body: DisciplineScroll(
        children: [
          AsyncSection<List<RoutineDay>>(
            value: routines,
            onRetry: () => ref.invalidate(routinesTodayProvider),
            builder: (_) {
              if (day == null) {
                return const EmptyHint(
                  message: 'This routine no longer exists.',
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _StepsCard(day: day),
                  const SizedBox(height: AppSpacing.md),
                  _WeekCard(day: day),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _StepsCard extends ConsumerWidget {
  const _StepsCard({required this.day});

  final RoutineDay day;

  Future<void> _move(WidgetRef ref, BuildContext context, int from, int to) {
    final ids = [for (final s in day.steps) s.step.id];
    ids.insert(to, ids.removeAt(from));
    return runGuarded(
      context,
      () =>
          ref.read(routineRepositoryProvider).reorderSteps(day.routine.id, ids),
    );
  }

  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    RoutineStep step,
  ) async {
    final ok = await confirmDestructive(
      context,
      title: 'Remove step?',
      message: 'Past completions are kept.',
      confirmLabel: 'Remove',
    );
    if (!ok || !context.mounted) return;
    await runGuarded(
      context,
      () => ref.read(routineRepositoryProvider).archiveStep(step.id),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final steps = day.steps;
    return HealthCard(
      title: 'Steps',
      actionLabel: 'Add step',
      onAction: () => showTextEntrySheet(
        context,
        title: 'Add step',
        label: 'Step',
        saveLabel: 'Add step',
        onSave: (t) =>
            ref.read(routineRepositoryProvider).addStep(day.routine.id, t),
      ),
      child: steps.isEmpty
          ? const EmptyHint(message: 'No steps yet. Add the first one.')
          : Column(
              children: [
                for (var i = 0; i < steps.length; i++)
                  Row(
                    key: ValueKey('step-${steps[i].step.id}'),
                    children: [
                      SizedBox(
                        width: 24,
                        child: Text(
                          '${i + 1}',
                          style: text.labelMedium?.copyWith(
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: AppSpacing.md,
                          ),
                          child: Text(
                            steps[i].step.title,
                            style: text.bodyLarge,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Move up',
                        icon: const Icon(Icons.arrow_upward, size: 20),
                        onPressed: i == 0
                            ? null
                            : () => _move(ref, context, i, i - 1),
                      ),
                      IconButton(
                        tooltip: 'Move down',
                        icon: const Icon(Icons.arrow_downward, size: 20),
                        onPressed: i == steps.length - 1
                            ? null
                            : () => _move(ref, context, i, i + 1),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Step options',
                        onSelected: (v) {
                          if (v == 'edit') {
                            showTextEntrySheet(
                              context,
                              title: 'Edit step',
                              label: 'Step',
                              saveLabel: 'Save changes',
                              initial: steps[i].step.title,
                              onSave: (t) => ref
                                  .read(routineRepositoryProvider)
                                  .updateStep(steps[i].step.id, t),
                            );
                          } else {
                            _remove(context, ref, steps[i].step);
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'edit',
                            child: Text('Edit step'),
                          ),
                          PopupMenuItem(
                            value: 'remove',
                            child: Text('Remove step'),
                          ),
                        ],
                      ),
                    ],
                  ),
              ],
            ),
    );
  }
}

/// Completion for the last seven days, as a bar per day.
class _WeekCard extends ConsumerWidget {
  const _WeekCard({required this.day});

  final RoutineDay day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final completions = ref.watch(routineCompletionsProvider);
    final p = context.palette;
    final text = Theme.of(context).textTheme;

    return HealthCard(
      title: 'Last 7 days',
      child: AsyncSection<List<RoutineStepCompletion>>(
        value: completions,
        onRetry: () => ref.invalidate(routineCompletionsProvider),
        builder: (all) {
          final rates = routineHistory(
            activeStepIds: {for (final s in day.steps) s.step.id},
            completions: all.where((c) => c.routineId == day.routine.id),
            from: addDays(today, -6),
            to: today,
          );
          if (day.steps.isEmpty) {
            return const EmptyHint(message: 'Add steps to see history.');
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final r in rates)
                Expanded(
                  child: Semantics(
                    label:
                        '${formatShortDate(r.day)}, ${r.completed} of ${r.total} steps',
                    excludeSemantics: true,
                    child: Column(
                      children: [
                        SizedBox(
                          height: 56,
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: Container(
                              width: 14,
                              height: 4 + 52 * r.fraction,
                              decoration: BoxDecoration(
                                color: r.isComplete
                                    ? p.primary
                                    : p.primary.withValues(alpha: 0.35),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          shortWeekdayLetter(r.day),
                          style: text.labelMedium,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

String shortWeekdayLetter(DateTime d) =>
    const ['M', 'T', 'W', 'T', 'F', 'S', 'S'][d.weekday - 1];
