import 'health_metric.dart';

enum WorkoutType {
  walk('Walk'),
  run('Run'),
  cycle('Cycle'),
  strength('Strength'),
  yoga('Yoga'),
  swim('Swim'),
  sports('Sports'),
  other('Other');

  const WorkoutType(this.label);
  final String label;

  static WorkoutType fromName(String name) => WorkoutType.values.firstWhere(
    (t) => t.name == name,
    orElse: () => WorkoutType.other,
  );
}

class Workout {
  const Workout({
    required this.id,
    required this.type,
    required this.durationMinutes,
    required this.startedAt,
    required this.source,
    this.customLabel,
    this.notes,
    this.externalId,
  });

  final int id;
  final WorkoutType type;

  /// Only used when [type] is [WorkoutType.other].
  final String? customLabel;
  final int durationMinutes;
  final DateTime startedAt;
  final String? notes;
  final MetricSource source;
  final String? externalId;

  bool get isManual => source == MetricSource.manual;

  String get displayName {
    final custom = customLabel?.trim();
    if (type == WorkoutType.other && custom != null && custom.isNotEmpty) {
      return custom;
    }
    return type.label;
  }
}
