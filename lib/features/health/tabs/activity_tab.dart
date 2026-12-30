import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../domain/models/health_metric.dart';
import '../../dashboard/providers/dashboard_providers.dart';
import '../../settings/providers/settings_providers.dart';
import '../health_metric_spec.dart';
import '../providers/health_providers.dart';
import '../widgets/health_common.dart';
import '../widgets/metric_panel.dart';
import 'tab_scroll.dart';

const activityTypes = [
  HealthMetricType.steps,
  HealthMetricType.distance,
  HealthMetricType.activeMinutes,
  HealthMetricType.caloriesBurned,
];

/// Steps, distance, active minutes and calories burned.
class ActivityTab extends ConsumerStatefulWidget {
  const ActivityTab({super.key});

  @override
  ConsumerState<ActivityTab> createState() => _ActivityTabState();
}

class _ActivityTabState extends ConsumerState<ActivityTab> {
  HealthMetricType _type = HealthMetricType.steps;

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    return TabScroll(
      children: [
        HealthCard(
          title: 'Today',
          child: StatGrid(
            tiles: [
              for (final t in activityTypes)
                _TodayTile(
                  type: t,
                  today: today,
                  onTap: () => setState(() => _type = t),
                ),
            ],
          ),
        ),
        ChoiceRow<HealthMetricType>(
          options: activityTypes,
          selected: _type,
          labelOf: (t) => MetricSpec.of(t).title,
          onSelected: (t) => setState(() => _type = t),
        ),
        if (_type == HealthMetricType.steps) const _StepsTargetLine(),
        MetricPanel(type: _type),
      ],
    );
  }
}

/// The daily steps target from Settings, shown above the steps panel.
class _StepsTargetLine extends ConsumerWidget {
  const _StepsTargetLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final target = ref.watch(stepsTargetProvider).value;
    if (target == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Text('Daily target: ${formatInt(target)} steps (set in Settings)'),
    );
  }
}

class _TodayTile extends ConsumerWidget {
  const _TodayTile({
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
    final value = ref.watch(todayValueProvider(type));
    final day = value.value;

    final String text;
    String? caption;
    if (value.hasError) {
      text = '--';
      caption = 'Unavailable';
    } else if (!value.hasValue) {
      text = '...';
    } else if (day == null) {
      text = '--';
      caption = 'Not logged today';
    } else {
      text = spec.format(day.value);
    }

    return StatTile(
      label: spec.title,
      value: text,
      caption: caption,
      icon: spec.icon,
      badge: day?.primary.source,
      onTap: onTap,
    );
  }
}
