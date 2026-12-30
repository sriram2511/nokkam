import '../../core/utils/date_utils.dart';
import '../models/health_metric.dart';
import 'unit_conversion.dart';

/// The value shown for one calendar day, plus the records behind it.
class DailyValue {
  const DailyValue({
    required this.day,
    required this.value,
    required this.primary,
    this.alternate,
    this.alternateValue,
  });

  final DateTime day;

  /// [primary] converted to the requested display unit.
  final double value;

  /// The record chosen for the day. Imported beats manual; otherwise the most
  /// recent record wins.
  final HealthMetric primary;

  /// The latest record from a different source than [primary], if any. It is
  /// shown next to the primary value, never merged or summed with it.
  final HealthMetric? alternate;
  final double? alternateValue;
}

/// Groups records by local day and chooses what to display.
abstract final class DailyAggregator {
  /// Chooses the display record among records of the same day.
  /// Imported records win over manual ones. Ties go to the latest
  /// `measuredAt`, then the highest id.
  static HealthMetric pick(List<HealthMetric> sameDay) {
    assert(sameDay.isNotEmpty);
    final sorted = [...sameDay]..sort(_priority);
    return sorted.first;
  }

  static int _priority(HealthMetric a, HealthMetric b) {
    if (a.isManual != b.isManual) return a.isManual ? 1 : -1;
    final byTime = b.measuredAt.compareTo(a.measuredAt);
    return byTime != 0 ? byTime : b.id.compareTo(a.id);
  }

  /// Returns one [DailyValue] per day that has data, oldest first.
  /// [weightUnit] converts weight records; other types keep their own unit.
  static List<DailyValue> byDay(
    List<HealthMetric> metrics, {
    WeightUnit? weightUnit,
  }) {
    final groups = <DateTime, List<HealthMetric>>{};
    for (final m in metrics) {
      groups.putIfAbsent(dateOnly(m.measuredAt), () => []).add(m);
    }

    double convert(HealthMetric m) {
      if (m.type == HealthMetricType.weight && weightUnit != null) {
        return WeightConversion.convert(
          m.value,
          WeightUnit.fromLabel(m.unit),
          weightUnit,
        );
      }
      return m.value;
    }

    final days = groups.keys.toList()..sort();
    return [
      for (final day in days)
        () {
          final records = [...groups[day]!]..sort(_priority);
          final primary = records.first;
          final alt = records
              .where((r) => r.source != primary.source)
              .firstOrNull;
          return DailyValue(
            day: day,
            value: convert(primary),
            primary: primary,
            alternate: alt,
            alternateValue: alt == null ? null : convert(alt),
          );
        }(),
    ];
  }
}
