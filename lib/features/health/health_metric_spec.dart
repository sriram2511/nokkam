import 'package:material_ui/material_ui.dart';

import '../../core/utils/date_utils.dart';
import '../../domain/models/health_metric.dart';

/// Display and entry details for one metric type. Keeps labels, units and
/// formatting out of the widgets that use them.
class MetricSpec {
  const MetricSpec({
    required this.type,
    required this.title,
    required this.fieldLabel,
    required this.unit,
    required this.icon,
    required String Function(double value, String unit) formatter,
    this.allowDecimal = false,
  }) : _format = formatter;

  final HealthMetricType type;

  /// Short name used for tabs, tiles and headings.
  final String title;
  final String fieldLabel;

  /// Unit stored with new records. Weight uses the unit the user picks.
  final String unit;
  final IconData icon;
  final bool allowDecimal;
  final String Function(double value, String unit) _format;

  /// Formats [value] for display. [unit] only matters for weight.
  String format(double value, {String? unit}) =>
      _format(value, unit ?? this.unit);

  String formatRecord(HealthMetric m) => format(m.value, unit: m.unit);

  static String _plain(double v, String unit) => '${trimDecimal(v)} $unit';

  static final _all = <HealthMetricType, MetricSpec>{
    HealthMetricType.steps: MetricSpec(
      type: HealthMetricType.steps,
      title: 'Steps',
      fieldLabel: 'Steps',
      unit: 'steps',
      icon: Icons.directions_walk_outlined,
      formatter: (v, _) => formatInt(v),
    ),
    HealthMetricType.distance: const MetricSpec(
      type: HealthMetricType.distance,
      title: 'Distance',
      fieldLabel: 'Walking distance (km)',
      unit: 'km',
      icon: Icons.route_outlined,
      formatter: _plain,
      allowDecimal: true,
    ),
    HealthMetricType.activeMinutes: MetricSpec(
      type: HealthMetricType.activeMinutes,
      title: 'Active minutes',
      fieldLabel: 'Active minutes',
      unit: 'min',
      icon: Icons.timer_outlined,
      formatter: (v, _) => '${formatInt(v)} min',
    ),
    HealthMetricType.caloriesBurned: MetricSpec(
      type: HealthMetricType.caloriesBurned,
      title: 'Calories burned',
      fieldLabel: 'Calories burned (kcal)',
      unit: 'kcal',
      icon: Icons.local_fire_department_outlined,
      formatter: (v, _) => '${formatInt(v)} kcal',
    ),
    HealthMetricType.sleepMinutes: MetricSpec(
      type: HealthMetricType.sleepMinutes,
      title: 'Sleep',
      fieldLabel: 'Sleep',
      unit: 'min',
      icon: Icons.bedtime_outlined,
      formatter: (v, _) => formatDuration(Duration(minutes: v.round())),
    ),
    HealthMetricType.weight: const MetricSpec(
      type: HealthMetricType.weight,
      title: 'Weight',
      fieldLabel: 'Weight',
      unit: 'kg',
      icon: Icons.monitor_weight_outlined,
      formatter: _plain,
      allowDecimal: true,
    ),
    HealthMetricType.bodyFat: const MetricSpec(
      type: HealthMetricType.bodyFat,
      title: 'Body fat',
      fieldLabel: 'Body fat (%)',
      unit: '%',
      icon: Icons.percent_outlined,
      formatter: _plain,
      allowDecimal: true,
    ),
  };

  static MetricSpec of(HealthMetricType type) => _all[type]!;
}
