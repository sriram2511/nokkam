import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../domain/models/personal_goal.dart';
import '../../../domain/services/discipline_rules.dart';
import '../../dashboard/providers/dashboard_providers.dart';
import '../../dashboard/widgets/dashboard_primitives.dart';
import '../../health/widgets/health_common.dart';
import '../goal_detail_page.dart';
import '../providers/discipline_providers.dart';
import '../sheets/goal_sheets.dart';
import '../widgets/discipline_common.dart';

class GoalsTab extends ConsumerWidget {
  const GoalsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goals = ref.watch(personalGoalsProvider);
    final today = ref.watch(todayProvider);
    return DisciplineScroll(
      children: [
        AsyncSection<List<PersonalGoal>>(
          value: goals,
          onRetry: () => ref.invalidate(personalGoalsProvider),
          builder: (list) {
            if (list.isEmpty) {
              return HealthCard(
                child: EmptyHint(
                  message:
                      'No goals yet. Set one long-term goal to work toward.',
                  actionLabel: 'Add goal',
                  onAction: () => showGoalFormSheet(context),
                ),
              );
            }
            return Column(
              children: [
                for (var i = 0; i < list.length; i++) ...[
                  if (i > 0) const SizedBox(height: AppSpacing.md),
                  GoalCard(goal: list[i], today: today),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

class GoalCard extends StatelessWidget {
  const GoalCard({super.key, required this.goal, required this.today});

  final PersonalGoal goal;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final percent = goalProgressPercent(goal);
    final overdue = isGoalOverdue(goal, today);
    final target = goal.targetDate;
    final done = goal.milestones.where((m) => m.isCompleted).length;

    return DashboardCard(
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => GoalDetailPage(goalId: goal.id)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(goal.title, style: text.titleMedium)),
              if (isGoalAchieved(goal)) const TagLabel('Achieved'),
              if (overdue) const TagLabel('Past target', emphasis: true),
              Icon(Icons.chevron_right, color: p.textSecondary),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            [
              if (target != null)
                'Target ${relativeTargetLabel(target, today)}',
              if (goal.usesMilestones)
                '$done of ${goal.milestones.length} milestones',
            ].join(' · '),
            style: text.bodySmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(child: ThinProgressBar(value: percent / 100)),
              const SizedBox(width: AppSpacing.md),
              Text('$percent%', style: text.labelMedium),
            ],
          ),
        ],
      ),
    );
  }
}
