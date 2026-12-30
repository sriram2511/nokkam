import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../domain/models/health_metric.dart';
import '../../../domain/models/workout.dart';
import '../../../domain/services/trend_calculator.dart';
import '../../../domain/services/workout_stats.dart';
import '../../dashboard/providers/dashboard_providers.dart';
import '../../../shared/charts/trend_chart.dart';
import '../health_metric_spec.dart';
import '../health_section.dart';
import '../providers/health_providers.dart';
import '../sheets/metric_entry_sheet.dart';
import '../sheets/workout_sheet.dart';
import '../widgets/health_common.dart';
import '../widgets/health_connect_card.dart';
import 'tab_scroll.dart';

const _weeklyTypes = [
  HealthMetricType.steps,
  HealthMetricType.activeMinutes,
  HealthMetricType.sleepMinutes,
  HealthMetricType.weight,
];

HealthSection _sectionFor(HealthMetricType type) => switch (type) {
  HealthMetricType.weight || HealthMetricType.bodyFat => HealthSection.body,
  HealthMetricType.sleepMinutes => HealthSection.sleep,
  _ => HealthSection.activity,
};

/// Latest figures, weekly progress and trends across the Health page.
class OverviewTab extends ConsumerWidget {
  const OverviewTab({super.key, required this.onOpen});

  final ValueChanged<HealthSection> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final workouts = ref.watch(workoutsProvider);

    final anyLoading =
        workouts.isLoading ||
        HealthMetricType.values.any(
          (t) => ref.watch(latestValueProvider(t)).isLoading,
        );
    final hasAnyData =
        (workouts.value?.isNotEmpty ?? false) ||
        HealthMetricType.values.any(
          (t) => ref.watch(latestValueProvider(t)).value != null,
        );

    if (!anyLoading && !hasAnyData) {
      return TabScroll(
        children: [
          HealthCard(
            title: 'Nothing tracked yet',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Log a weight, steps, sleep or a workout to see your '
                  'overview here.',
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: context.palette.textSecondary),
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  children: [
                    OutlinedButton(
                      onPressed: () => showMetricEntrySheet(
                        context,
                        HealthMetricType.weight,
                      ),
                      child: const Text('Log weight'),
                    ),
                    OutlinedButton(
                      onPressed: () => showWorkoutSheet(context),
                      child: const Text('Log workout'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const HealthConnectCard(),
          const HealthDisclaimer(),
        ],
      );
    }

    return TabScroll(
      children: [
        HealthCard(
          title: 'Latest',
          child: StatGrid(
            tiles: [
              _LatestTile(
                type: HealthMetricType.weight,
                today: today,
                onTap: () => onOpen(HealthSection.body),
              ),
              const _BmiTile(),
              _LatestTile(
                type: HealthMetricType.bodyFat,
                today: today,
                onTap: () => onOpen(HealthSection.body),
              ),
              _LatestTile(
                type: HealthMetricType.sleepMinutes,
                today: today,
                onTap: () => onOpen(HealthSection.sleep),
              ),
            ],
          ),
        ),
        HealthCard(
          title: 'Weekly progress',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final t in _weeklyTypes)
                _WeekRow(
                  type: t,
                  today: today,
                  onTap: () => onOpen(_sectionFor(t)),
                ),
              _WorkoutWeekRow(
                workouts: workouts,
                today: today,
                onTap: () => onOpen(HealthSection.workouts),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Averages use the days you logged in the last 7 days, '
                'compared with the 7 days before.',
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ],
          ),
        ),
        HealthCard(
          title: 'Trends',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _MiniTrend(
                type: HealthMetricType.steps,
                days: 14,
                kind: TrendChartKind.bar,
                caption: 'Steps, last 14 days',
              ),
              const SizedBox(height: AppSpacing.lg),
              _MiniTrend(
                type: HealthMetricType.sleepMinutes,
                days: 14,
                kind: TrendChartKind.bar,
                caption: 'Sleep, last 14 days',
              ),
              const SizedBox(height: AppSpacing.lg),
              _MiniTrend(
                type: HealthMetricType.weight,
                days: 30,
                kind: TrendChartKind.line,
                caption: 'Weight, last 30 days',
              ),
            ],
          ),
        ),
        const HealthConnectCard(),
        const HealthDisclaimer(),
      ],
    );
  }
}

class _LatestTile extends ConsumerWidget {
  const _LatestTile({
    required this.type,
    required this.today,
    required this.onTap,
  });

  final HealthMetricType type;
  final DateTime today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spec = MetricSpec.of(type);
    final latest = ref.watch(latestValueProvider(type));
    final v = latest.value;
    return StatTile(
      label: type == HealthMetricType.sleepMinutes ? 'Last sleep' : spec.title,
      value: latest.hasError
          ? '--'
          : !latest.hasValue
          ? '...'
          : v == null
          ? '--'
          : spec.formatRecord(v.primary),
      caption: latest.hasError
          ? 'Unavailable'
          : v == null
          ? 'Not logged'
          : relativeDayLabel(v.day, today),
      icon: spec.icon,
      badge: v?.primary.source,
      onTap: onTap,
    );
  }
}

class _BmiTile extends ConsumerWidget {
  const _BmiTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bmi = ref.watch(bmiProvider);
    final r = bmi.value;
    return StatTile(
      label: 'BMI',
      value: bmi.hasError
          ? '--'
          : !bmi.hasValue
          ? '...'
          : r == null
          ? '--'
          : r.value.toStringAsFixed(1),
      caption: r == null ? 'Needs height and weight' : r.band.rangeLabel,
      icon: Icons.straighten_outlined,
    );
  }
}

class _WeekRow extends ConsumerWidget {
  const _WeekRow({
    required this.type,
    required this.today,
    required this.onTap,
  });

  final HealthMetricType type;
  final DateTime today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spec = MetricSpec.of(type);
    final series = ref.watch(dailySeriesProvider(type));
    final unit = type == HealthMetricType.weight
        ? ref.watch(weightDisplayUnitProvider).label
        : null;
    String f(double v) => spec.format(v, unit: unit);

    final String value;
    String? delta;
    if (series.hasError) {
      value = 'Unavailable';
    } else if (!series.hasValue) {
      value = '...';
    } else {
      final c = TrendCalculator.compare(series.requireValue, today);
      value = c.currentAverage == null ? '--' : f(c.currentAverage!);
      final d = c.delta;
      if (d != null) {
        final sign = d > 0 ? '+' : (d < 0 ? '-' : '');
        delta = '$sign${f(d.abs())}';
      }
    }
    return _OverviewRow(
      label: type == HealthMetricType.sleepMinutes
          ? 'Sleep (avg)'
          : '${spec.title} (avg)',
      value: value,
      delta: delta,
      onTap: onTap,
    );
  }
}

class _WorkoutWeekRow extends StatelessWidget {
  const _WorkoutWeekRow({
    required this.workouts,
    required this.today,
    required this.onTap,
  });

  final AsyncValue<List<Workout>> workouts;
  final DateTime today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    String value = '...';
    String? delta;
    if (workouts.hasError) {
      value = 'Unavailable';
    } else if (workouts.hasValue) {
      final c = WorkoutStats.compare(workouts.requireValue, today);
      value =
          '${c.current.count} '
          '(${formatDuration(Duration(minutes: c.current.minutes))})';
      final d = c.current.count - c.previous.count;
      delta = '${d > 0 ? '+' : (d < 0 ? '-' : '')}${d.abs()}';
    }
    return _OverviewRow(
      label: 'Workouts',
      value: value,
      delta: delta,
      onTap: onTap,
    );
  }
}

class _OverviewRow extends StatelessWidget {
  const _OverviewRow({
    required this.label,
    required this.value,
    required this.delta,
    required this.onTap,
  });

  final String label;
  final String value;
  final String? delta;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: AppSpacing.md,
          horizontal: AppSpacing.xs,
        ),
        child: Row(
          children: [
            Expanded(child: Text(label, style: text.bodyMedium)),
            Text(value, style: text.titleSmall),
            if (delta != null) ...[
              const SizedBox(width: AppSpacing.sm),
              Text(delta!, style: text.bodySmall),
            ],
          ],
        ),
      ),
    );
  }
}

class _MiniTrend extends ConsumerWidget {
  const _MiniTrend({
    required this.type,
    required this.days,
    required this.kind,
    required this.caption,
  });

  final HealthMetricType type;
  final int days;
  final TrendChartKind kind;
  final String caption;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final series = ref.watch(dailySeriesProvider(type));
    final today = ref.watch(todayProvider);
    final spec = MetricSpec.of(type);
    final unit = type == HealthMetricType.weight
        ? ref.watch(weightDisplayUnitProvider).label
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(caption, style: text.titleSmall),
        const SizedBox(height: AppSpacing.sm),
        AsyncSection(
          value: series,
          loadingHeight: 100,
          builder: (s) => TrendChart(
            points: TrendCalculator.lastDays(s, today, days),
            kind: kind,
            height: 100,
            formatValue: (v) => spec.format(v, unit: unit),
            semanticLabel: caption,
          ),
        ),
      ],
    );
  }
}
