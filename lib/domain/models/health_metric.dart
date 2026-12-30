enum HealthMetricType {
  steps(isDailyTotal: true),
  sleepMinutes(isDailyTotal: true),
  weight,
  bodyFat,
  distance(isDailyTotal: true),
  activeMinutes(isDailyTotal: true),
  caloriesBurned(isDailyTotal: true);

  const HealthMetricType({this.isDailyTotal = false});

  /// Daily totals have one manual entry per day (saving again edits it).
  /// Other types, such as weight, can have several entries per day.
  final bool isDailyTotal;

  static HealthMetricType? fromName(String name) {
    for (final t in values) {
      if (t.name == name) return t;
    }
    return null;
  }
}

enum WeightUnit {
  kg('kg'),
  lb('lb');

  const WeightUnit(this.label);
  final String label;

  static WeightUnit fromLabel(String label) => WeightUnit.values.firstWhere(
    (u) => u.label == label,
    orElse: () => WeightUnit.kg,
  );
}

/// Where a metric came from. `healthConnect` is reserved for the future
/// integration so imported data can be told apart from manual entries.
enum MetricSource { manual, healthConnect }

class HealthMetric {
  const HealthMetric({
    required this.id,
    required this.type,
    required this.value,
    required this.unit,
    required this.measuredAt,
    required this.source,
    this.externalId,
    this.originApp,
  });

  final int id;
  final HealthMetricType type;
  final double value;
  final String unit;
  final DateTime measuredAt;
  final MetricSource source;

  /// Record id in the originating system (for example Health Connect), used to
  /// avoid importing the same record twice. Null for manual entries.
  final String? externalId;

  /// Package name of the app that wrote an imported record. Null for manual
  /// entries and for imports made before schema 9.
  final String? originApp;

  bool get isManual => source == MetricSource.manual;
}
