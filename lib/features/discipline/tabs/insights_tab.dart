import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../domain/services/discipline_insights.dart';
import '../../dashboard/providers/dashboard_providers.dart';
import '../../dashboard/widgets/dashboard_primitives.dart';
import '../../health/widgets/health_common.dart';
import '../providers/discipline_providers.dart';
import '../widgets/discipline_common.dart';

/// Habit consistency, weekly summary, completion trend and missed days. All
/// figures come from [buildInsights], which uses the shared scheduling rule.
class InsightsTab extends ConsumerWidget {
  const InsightsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final insights = ref.watch(insightsProvider);
    final today = ref.watch(todayProvider);
    return DisciplineScroll(
      children: [
        AsyncSection<DisciplineInsights>(
          value: insights,
          onRetry: () => ref.invalidate(allHabitsProvider),
          loadingHeight: 160,
          builder: (i) {
            final week = i.thisWeek;
            if (!i.hasHabitData && week.prioritiesPlanned == 0) {
              return const HealthCard(
                child: EmptyHint(
                  message:
                      'Insights appear once you have habit or priority '
                      'history. Add a habit and check in for a few days.',
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _WeekSummaryCard(insights: i),
                const SizedBox(height: AppSpacing.md),
                _TrendCard(insights: i),
                const SizedBox(height: AppSpacing.md),
                _ConsistencyCard(insights: i),
                const SizedBox(height: AppSpacing.md),
                _MissedCard(insights: i, today: today),
              ],
            );
          },
        ),
      ],
    );
  }
}

String _weekRange(DateTime start) {
  final end = addDays(start, 6);
  return '${formatShortDate(start)} to ${formatShortDate(end)}';
}

class _WeekSummaryCard extends StatelessWidget {
  const _WeekSummaryCard({required this.insights});

  final DisciplineInsights insights;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final w = insights.thisWeek;
    final prev = insights.previousWeek;

    String? change;
    if (prev != null && prev.habitsScheduled > 0 && w.habitsScheduled > 0) {
      final diff = w.habitPercent - prev.habitPercent;
      change = diff == 0
          ? 'Same as last week'
          : '${diff > 0 ? 'Up' : 'Down'} ${diff.abs()} points from last week';
    }

    return HealthCard(
      title: 'This week',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_weekRange(w.weekStart), style: text.bodySmall),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              _Figure(
                label: 'Habits done',
                value: w.habitsScheduled == 0
                    ? '--'
                    : '${w.habitsCompleted}/${w.habitsScheduled}',
              ),
              _Figure(
                label: 'Consistency',
                value: w.habitsScheduled == 0 ? '--' : '${w.habitPercent}%',
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              _Figure(label: 'Missed days', value: '${w.missedHabitDays}'),
              _Figure(
                label: 'Priorities done',
                value: w.prioritiesPlanned == 0
                    ? '--'
                    : '${w.prioritiesCompleted}/${w.prioritiesPlanned}',
              ),
            ],
          ),
          if (change != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(change, style: text.bodySmall),
          ],
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value});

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

/// Habit completion for the last six weeks, one bar per week.
class _TrendCard extends StatelessWidget {
  const _TrendCard({required this.insights});

  final DisciplineInsights insights;

  static const _barHeight = 72.0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final weeks = insights.weeks;

    return HealthCard(
      title: 'Weekly trend',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < weeks.length; i++)
            Expanded(
              child: Semantics(
                label:
                    'Week of ${formatShortDate(weeks[i].weekStart)}, '
                    '${weeks[i].habitsScheduled == 0 ? 'no habits scheduled' : '${weeks[i].habitPercent} percent'}',
                excludeSemantics: true,
                child: Column(
                  children: [
                    Text(
                      weeks[i].habitsScheduled == 0
                          ? '--'
                          : '${weeks[i].habitPercent}%',
                      style: text.labelMedium,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    SizedBox(
                      height: _barHeight,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          width: 16,
                          height: 4 + (_barHeight - 4) * weeks[i].habitRate,
                          decoration: BoxDecoration(
                            color: i == weeks.length - 1
                                ? p.primary
                                : p.primary.withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      formatShortDate(weeks[i].weekStart),
                      style: text.labelMedium?.copyWith(fontSize: 10),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ConsistencyCard extends StatelessWidget {
  const _ConsistencyCard({required this.insights});

  final DisciplineInsights insights;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final rows = [
      for (final c in insights.consistency)
        if (c.scheduled > 0) c,
    ];
    return HealthCard(
      title: 'Habit consistency',
      child: rows.isEmpty
          ? const EmptyHint(message: 'No habits scheduled in the last 30 days.')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Last ${DisciplineInsights.windowDays} days: '
                  '${insights.overallPercent}% overall',
                  style: text.bodySmall,
                ),
                const SizedBox(height: AppSpacing.md),
                for (final c in rows) ...[
                  LabeledBar(
                    label: c.habit.name,
                    fraction: c.rate,
                    trailing: '${c.percent}%',
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
              ],
            ),
    );
  }
}

class _MissedCard extends StatelessWidget {
  const _MissedCard({required this.insights, required this.today});

  final DisciplineInsights insights;
  final DateTime today;

  static const _shown = 10;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final missed = insights.recentMissed;
    return HealthCard(
      title: 'Missed days',
      child: missed.isEmpty
          ? EmptyHint(
              message:
                  'Nothing missed in the last ${DisciplineInsights.missedDays} '
                  'days.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final m in missed.take(_shown))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            m.habit.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodyMedium,
                          ),
                        ),
                        Text(
                          relativeDayLabel(m.day, today),
                          style: text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                if (missed.length > _shown)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      '+${missed.length - _shown} more in the last '
                      '${DisciplineInsights.missedDays} days',
                      style: text.bodySmall,
                    ),
                  ),
              ],
            ),
    );
  }
}
