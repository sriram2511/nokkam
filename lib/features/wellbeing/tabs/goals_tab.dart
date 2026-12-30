import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../domain/models/screen_time.dart';
import '../../../domain/models/usage_history.dart';
import '../../../domain/services/usage_insights.dart';
import '../../dashboard/providers/dashboard_providers.dart';
import '../../dashboard/widgets/dashboard_primitives.dart';
import '../../health/widgets/health_common.dart';
import '../../shared/sheet_utils.dart';
import '../providers/wellbeing_providers.dart';
import '../sheets/wellbeing_sheets.dart';
import '../widgets/wellbeing_common.dart';
import 'alerts_tab.dart' show showEnableResult;
import 'today_tab.dart';

/// A daily screen-time target and per-app targets, with today's progress.
class WellbeingGoalsTab extends ConsumerWidget {
  const WellbeingGoalsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goals = ref.watch(usageGoalsProvider);
    final screen = ref.watch(screenTimeProvider).value;
    final summary = screen is ScreenTimeAvailable ? screen.summary : null;

    return WellbeingScroll(
      children: [
        AsyncSection<List<UsageGoal>>(
          value: goals,
          onRetry: () => ref.invalidate(usageGoalsProvider),
          loadingHeight: 120,
          builder: (list) {
            final daily = list.where((g) => g.isTotal).firstOrNull;
            final apps = list.where((g) => !g.isTotal).toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _GoalCard(
                  title: 'Daily target',
                  emptyMessage:
                      'Set how much total app time you want to stay under '
                      'each day.',
                  goal: daily,
                  summary: summary,
                  addLabel: 'Set daily target',
                  onAdd: () => showUsageTargetSheet(context, total: true),
                  onEdit: () => showUsageTargetSheet(
                    context,
                    existing: daily,
                    total: true,
                  ),
                  onDelete: daily == null
                      ? null
                      : () => _delete(context, ref, daily, 'daily target'),
                ),
                const SizedBox(height: AppSpacing.md),
                HealthCard(
                  title: 'App targets',
                  actionLabel: 'Add',
                  onAction: () => showUsageTargetSheet(context),
                  child: apps.isEmpty
                      ? const EmptyHint(
                          message:
                              'No app targets. Add one to limit a single app, '
                              'for example a social or video app.',
                        )
                      : Column(
                          children: [
                            for (var i = 0; i < apps.length; i++) ...[
                              if (i > 0) const SizedBox(height: AppSpacing.lg),
                              _AppGoalRow(goal: apps[i], summary: summary),
                            ],
                          ],
                        ),
                ),
                const SizedBox(height: AppSpacing.md),
                const _GoalAlertsCard(),
              ],
            );
          },
        ),
      ],
    );
  }
}

Future<void> _delete(
  BuildContext context,
  WidgetRef ref,
  UsageGoal goal,
  String name,
) async {
  final ok = await confirmDestructive(
    context,
    title: 'Remove $name?',
    message: 'Your usage history is not affected.',
    confirmLabel: 'Remove',
  );
  if (ok) await ref.read(wellbeingActionsProvider).deleteGoal(goal.key);
}

class _GoalCard extends StatelessWidget {
  const _GoalCard({
    required this.title,
    required this.emptyMessage,
    required this.goal,
    required this.summary,
    required this.addLabel,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
  });

  final String title;
  final String emptyMessage;
  final UsageGoal? goal;
  final ScreenTimeDailySummary? summary;
  final String addLabel;
  final VoidCallback onAdd;
  final VoidCallback onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final g = goal;
    return HealthCard(
      title: title,
      child: g == null
          ? EmptyHint(
              message: emptyMessage,
              actionLabel: addLabel,
              onAction: onAdd,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (summary == null)
                  Text(
                    'Target: ${formatDuration(g.target)} a day. Progress '
                    'appears once usage access is on.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  )
                else
                  GoalProgressView(progress: goalProgressFor(g, summary!)),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(onPressed: onEdit, child: const Text('Edit')),
                    TextButton(
                      onPressed: onDelete,
                      style: TextButton.styleFrom(
                        foregroundColor: context.palette.danger,
                      ),
                      child: const Text('Remove'),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

class _AppGoalRow extends ConsumerWidget {
  const _AppGoalRow({required this.goal, required this.summary});

  final UsageGoal goal;
  final ScreenTimeDailySummary? summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                goal.appLabel ?? goal.packageName ?? '',
                style: text.titleSmall,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            IconButton(
              tooltip: 'Edit ${goal.appLabel ?? 'target'}',
              icon: const Icon(Icons.edit_outlined, size: 20),
              onPressed: () => showUsageTargetSheet(context, existing: goal),
            ),
            IconButton(
              tooltip: 'Remove ${goal.appLabel ?? 'target'}',
              icon: const Icon(Icons.delete_outline, size: 20),
              onPressed: () => _delete(
                context,
                ref,
                goal,
                'target for ${goal.appLabel ?? 'this app'}',
              ),
            ),
          ],
        ),
        if (summary == null)
          Text(
            'Target: ${formatDuration(goal.target)} a day.',
            style: text.bodySmall,
          )
        else
          GoalProgressView(progress: goalProgressFor(goal, summary!)),
      ],
    );
  }
}

class _GoalAlertsCard extends ConsumerWidget {
  const _GoalAlertsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(usageAlertSettingsProvider).value;
    final on = settings?.goalAlertsEnabled ?? false;
    return HealthCard(
      title: 'Target alerts',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Notify me when a target is reached'),
            subtitle: const Text('At most once per target per day.'),
            value: on,
            onChanged: settings == null
                ? null
                : (v) async {
                    final result = await ref
                        .read(wellbeingActionsProvider)
                        .setGoalAlerts(v);
                    if (context.mounted) showEnableResult(context, ref, result);
                  },
          ),
          const InfoNote(
            'Target alerts are checked occasionally, not continuously, so a '
            'notification can arrive after you pass the target.',
          ),
        ],
      ),
    );
  }
}
