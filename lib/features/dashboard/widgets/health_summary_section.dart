import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_routes.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../domain/models/health_metric.dart';
import '../../health/health_section.dart';
import '../../health/weight_sheet.dart';
import '../providers/dashboard_providers.dart';
import 'dashboard_primitives.dart';

class HealthSummarySection extends ConsumerWidget {
  const HealthSummarySection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final steps = ref.watch(latestMetricProvider(HealthMetricType.steps));
    final sleep = ref.watch(
      latestMetricProvider(HealthMetricType.sleepMinutes),
    );
    final weight = ref.watch(latestMetricProvider(HealthMetricType.weight));
    final today = ref.watch(todayProvider);

    final all = [steps, sleep, weight];
    final noneHaveData = all.every((a) => a.hasValue && a.value == null);
    void openHealth([HealthSection section = HealthSection.overview]) =>
        AppNavigator.open(context, AppRoute.health, arguments: section);

    return DashboardCard(
      onTap: openHealth,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Health',
            actionLabel: 'Log weight',
            onAction: () => showWeightSheet(context),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _MetricTile(
                label: 'Steps',
                async: steps,
                format: (m) => formatInt(m.value),
                today: today,
                onTap: () => openHealth(HealthSection.activity),
              ),
              _MetricTile(
                label: 'Sleep',
                async: sleep,
                format: (m) =>
                    formatDuration(Duration(minutes: m.value.round())),
                today: today,
                onTap: () => openHealth(HealthSection.sleep),
              ),
              _MetricTile(
                label: 'Weight',
                async: weight,
                format: (m) => '${trimDecimal(m.value)} ${m.unit}',
                today: today,
                onTap: () => openHealth(HealthSection.body),
              ),
            ],
          ),
          if (noneHaveData) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              "Health data isn't available yet.",
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.async,
    required this.format,
    required this.today,
    required this.onTap,
  });

  final VoidCallback onTap;
  final String label;
  final AsyncValue<HealthMetric?> async;
  final String Function(HealthMetric) format;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;

    final metric = async.value;
    final String value;
    final String? freshness;
    if (async.hasError) {
      value = '--';
      freshness = 'Unavailable';
    } else if (!async.hasValue) {
      value = '...';
      freshness = null;
    } else if (metric == null) {
      value = '--';
      freshness = null;
    } else {
      value = format(metric);
      freshness = relativeDayLabel(metric.measuredAt, today);
    }

    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.titleMedium?.copyWith(
                fontSize: 20,
                color: metric == null ? p.textSecondary : p.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(label, style: text.bodySmall),
            if (freshness != null) Text(freshness, style: text.labelMedium),
          ],
        ),
      ),
    );
  }
}
