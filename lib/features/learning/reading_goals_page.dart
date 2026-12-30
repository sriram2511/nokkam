import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/date_utils.dart';
import '../../domain/models/book.dart';
import '../dashboard/widgets/dashboard_primitives.dart';
import '../health/widgets/health_common.dart';
import 'providers/learning_providers.dart';
import 'sheets/goals_sheet.dart';
import 'widgets/learning_common.dart';

/// Daily and weekly page goals, with progress and streaks.
class ReadingGoalsPage extends ConsumerWidget {
  const ReadingGoalsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final stats = ref.watch(readingStatsProvider);
    final goals = ref.watch(readingGoalsProvider).value ?? ReadingGoals.none;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Reading goals'),
        shape: Border(bottom: BorderSide(color: p.border)),
        actions: [
          TextButton(
            onPressed: () => showGoalsSheet(context, goals),
            child: const Text('Edit'),
          ),
        ],
      ),
      body: stats.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: InlineError(
            message: "Couldn't load your goals.",
            onRetry: () => ref.invalidate(allSessionsProvider),
          ),
        ),
        data: (s) => LearningScroll(
          bottom: AppSpacing.xxl,
          children: [
            if (!goals.hasAny)
              DashboardCard(
                child: EmptyHint(
                  message:
                      'No goals set. Choose a daily or weekly page target.',
                  actionLabel: 'Set goals',
                  onAction: () => showGoalsSheet(context, goals),
                ),
              ),
            if (goals.dailyPages != null)
              GoalProgressCard(
                title: 'Today',
                pages: s.pagesToday,
                goal: goals.dailyPages!,
                met: s.dailyGoalMet,
              ),
            if (goals.weeklyPages != null)
              GoalProgressCard(
                title: 'This week',
                pages: s.pagesThisWeek,
                goal: goals.weeklyPages!,
                met: s.weeklyGoalMet,
                caption:
                    'Week of ${formatShortDate(ReadingMath.weekStart(s.today))}',
              ),
            HealthCard(
              title: 'Streak',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  StatGrid(
                    tiles: [
                      StatTile(
                        label: 'Current',
                        value: '${s.currentStreak}',
                        caption: s.currentStreak == 1 ? 'day' : 'days',
                      ),
                      StatTile(
                        label: 'Longest',
                        value: '${s.longestStreak}',
                        caption: s.longestStreak == 1 ? 'day' : 'days',
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'A streak counts days with any reading logged. It does '
                    'not depend on your goals.',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pages read against a goal, with a progress bar.
class GoalProgressCard extends StatelessWidget {
  const GoalProgressCard({
    super.key,
    required this.title,
    required this.pages,
    required this.goal,
    required this.met,
    this.caption,
  });

  final String title;
  final int pages;
  final int goal;
  final bool met;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final left = goal - pages;
    return HealthCard(
      title: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ThinProgressBar(value: goal <= 0 ? 0 : pages / goal),
          const SizedBox(height: AppSpacing.sm),
          Text('$pages of $goal pages', style: text.bodyLarge),
          const SizedBox(height: 2),
          Text(
            met
                ? 'Goal reached${pages > goal ? ' (+${pages - goal})' : ''}'
                : '$left pages to go',
            style: text.bodySmall,
          ),
          if (caption != null) Text(caption!, style: text.labelMedium),
        ],
      ),
    );
  }
}
