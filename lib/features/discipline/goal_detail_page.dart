import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import '../../data/providers.dart';
import '../../domain/models/personal_goal.dart';
import '../../domain/repositories/repositories.dart';
import '../../domain/services/discipline_rules.dart';
import '../dashboard/providers/dashboard_providers.dart';
import '../dashboard/widgets/completable_row.dart';
import '../dashboard/widgets/dashboard_primitives.dart';
import '../health/widgets/health_common.dart';
import '../shared/sheet_utils.dart';
import 'providers/discipline_providers.dart';
import 'sheets/goal_sheets.dart';
import 'sheets/text_entry_sheet.dart';
import 'widgets/discipline_common.dart';

/// One goal: progress, target date and milestones.
class GoalDetailPage extends ConsumerWidget {
  const GoalDetailPage({super.key, required this.goalId});

  final int goalId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final goals = ref.watch(personalGoalsProvider);
    final today = ref.watch(todayProvider);
    final goal = goals.value?.where((g) => g.id == goalId).firstOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Text(goal?.title ?? 'Goal'),
        shape: Border(bottom: BorderSide(color: p.border)),
        actions: [
          if (goal != null)
            IconButton(
              tooltip: 'Edit goal',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => showGoalFormSheet(context, goal: goal),
            ),
        ],
      ),
      body: DisciplineScroll(
        children: [
          AsyncSection<List<PersonalGoal>>(
            value: goals,
            onRetry: () => ref.invalidate(personalGoalsProvider),
            builder: (_) {
              final g = goal;
              if (g == null) {
                return const EmptyHint(message: 'This goal no longer exists.');
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ProgressCard(goal: g, today: today),
                  const SizedBox(height: AppSpacing.md),
                  _MilestonesCard(goal: g),
                  const SizedBox(height: AppSpacing.md),
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: p.danger),
                    onPressed: () async {
                      final ok = await confirmDestructive(
                        context,
                        title: 'Archive goal?',
                        message: 'It will leave your goals list.',
                        confirmLabel: 'Archive',
                      );
                      if (!ok || !context.mounted) return;
                      final navigator = Navigator.of(context);
                      final messenger = ScaffoldMessenger.of(context);
                      try {
                        await ref
                            .read(personalGoalRepositoryProvider)
                            .archiveGoal(g.id);
                        navigator.pop();
                      } catch (_) {
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text("Couldn't archive that goal."),
                          ),
                        );
                      }
                    },
                    child: const Text('Archive goal'),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.goal, required this.today});

  final PersonalGoal goal;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final percent = goalProgressPercent(goal);
    final target = goal.targetDate;
    return HealthCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('$percent%', style: text.headlineSmall),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  goal.usesMilestones ? 'from milestones' : 'set by you',
                  style: text.bodySmall,
                ),
              ),
              if (!goal.usesMilestones)
                TextButton(
                  onPressed: () => showGoalProgressSheet(context, goal),
                  child: const Text('Set progress'),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          ThinProgressBar(value: percent / 100),
          if (target != null) ...[
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Text(
                  'Target: ${relativeTargetLabel(target, today)}',
                  style: text.bodyMedium,
                ),
                const SizedBox(width: AppSpacing.sm),
                if (isGoalOverdue(goal, today))
                  const TagLabel('Past target', emphasis: true),
              ],
            ),
          ],
          if (goal.description != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(goal.description!, style: text.bodyMedium),
          ],
        ],
      ),
    );
  }
}

class _MilestonesCard extends ConsumerWidget {
  const _MilestonesCard({required this.goal});

  final PersonalGoal goal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(personalGoalRepositoryProvider);
    return HealthCard(
      title: 'Milestones',
      actionLabel: 'Add',
      onAction: () => showTextEntrySheet(
        context,
        title: 'Add milestone',
        label: 'Milestone',
        saveLabel: 'Add milestone',
        maxLength: 120,
        onSave: (t) => repo.addMilestone(goal.id, t),
      ),
      child: goal.milestones.isEmpty
          ? const EmptyHint(
              message:
                  'No milestones. Add some and progress follows them instead '
                  'of a number you set.',
            )
          : Column(
              children: [
                for (final m in goal.milestones)
                  CompletableRow(
                    key: ValueKey('milestone-${m.id}'),
                    title: m.title,
                    completed: m.isCompleted,
                    onToggle: (v) => runGuarded(
                      context,
                      () => repo.setMilestoneCompleted(m.id, completed: v),
                    ),
                    onTap: () => _edit(context, repo, m),
                  ),
              ],
            ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    PersonalGoalRepository repo,
    GoalMilestone m,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit milestone'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                showTextEntrySheet(
                  context,
                  title: 'Edit milestone',
                  label: 'Milestone',
                  saveLabel: 'Save changes',
                  initial: m.title,
                  maxLength: 120,
                  onSave: (t) => repo.updateMilestone(m.id, t),
                );
              },
            ),
            ListTile(
              leading: Icon(
                Icons.delete_outline,
                color: sheetContext.palette.danger,
              ),
              title: const Text('Delete milestone'),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                final ok = await confirmDestructive(
                  context,
                  title: 'Delete milestone?',
                  message: 'This cannot be undone.',
                  confirmLabel: 'Delete',
                );
                if (!ok || !context.mounted) return;
                await runGuarded(context, () => repo.deleteMilestone(m.id));
              },
            ),
          ],
        ),
      ),
    );
  }
}
