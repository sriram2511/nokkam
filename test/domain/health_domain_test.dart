import 'package:flutter_test/flutter_test.dart';
import 'package:nokkam/domain/models/health_metric.dart';
import 'package:nokkam/domain/models/workout.dart';
import 'package:nokkam/domain/services/bmi_calculator.dart';
import 'package:nokkam/domain/services/daily_aggregator.dart';
import 'package:nokkam/domain/services/health_validators.dart';
import 'package:nokkam/domain/services/trend_calculator.dart';
import 'package:nokkam/domain/services/unit_conversion.dart';
import 'package:nokkam/domain/services/workout_stats.dart';
import 'package:nokkam/shared/charts/chart_scale.dart';

int _id = 0;

HealthMetric _m(
  HealthMetricType type,
  double value,
  DateTime at, {
  String unit = 'kg',
  MetricSource source = MetricSource.manual,
}) => HealthMetric(
  id: ++_id,
  type: type,
  value: value,
  unit: unit,
  measuredAt: at,
  source: source,
);

void main() {
  final today = DateTime(2025, 1, 15);

  group('weight conversion', () {
    test('converts between kg and lb and back', () {
      expect(
        WeightConversion.convert(100, WeightUnit.kg, WeightUnit.lb),
        closeTo(220.46, 0.01),
      );
      expect(
        WeightConversion.convert(220.46, WeightUnit.lb, WeightUnit.kg),
        closeTo(100, 0.01),
      );
      expect(WeightConversion.convert(70, WeightUnit.kg, WeightUnit.kg), 70);
    });
  });

  group('BMI', () {
    test('uses height in cm and converts pounds', () {
      final kg = BmiCalculator.calculate(
        weight: 70,
        weightUnit: WeightUnit.kg,
        heightCm: 175,
      )!;
      expect(kg.value, closeTo(22.86, 0.01));
      expect(kg.band, BmiBand.middle);

      final lb = BmiCalculator.calculate(
        weight: 154.32,
        weightUnit: WeightUnit.lb,
        heightCm: 175,
      )!;
      expect(lb.value, closeTo(kg.value, 0.01));
    });

    test('is null without usable inputs', () {
      expect(
        BmiCalculator.calculate(
          weight: null,
          weightUnit: WeightUnit.kg,
          heightCm: 175,
        ),
        isNull,
      );
      expect(
        BmiCalculator.calculate(
          weight: 70,
          weightUnit: WeightUnit.kg,
          heightCm: null,
        ),
        isNull,
      );
      expect(
        BmiCalculator.calculate(
          weight: 70,
          weightUnit: WeightUnit.kg,
          heightCm: 0,
        ),
        isNull,
      );
    });

    test('band boundaries follow the displayed value', () {
      expect(BmiCalculator.bandFor(18.4), BmiBand.below);
      expect(BmiCalculator.bandFor(18.5), BmiBand.middle);
      expect(BmiCalculator.bandFor(24.96), BmiBand.above); // shows 25.0
      expect(BmiCalculator.bandFor(30), BmiBand.high);
    });
  });

  group('DailyAggregator', () {
    test(
      'an imported value is primary and the manual one is kept alongside',
      () {
        final manual = _m(
          HealthMetricType.steps,
          8000,
          DateTime(2025, 1, 15, 12),
          unit: 'steps',
        );
        final imported = _m(
          HealthMetricType.steps,
          9500,
          DateTime(2025, 1, 15, 7),
          unit: 'steps',
          source: MetricSource.healthConnect,
        );
        final day = DailyAggregator.byDay([manual, imported]).single;

        expect(day.value, 9500);
        expect(day.primary.source, MetricSource.healthConnect);
        expect(day.alternate!.source, MetricSource.manual);
        expect(day.alternateValue, 8000);
        // Never summed together.
        expect(day.value + day.alternateValue!, isNot(day.value));
      },
    );

    test('manual value is primary when nothing was imported', () {
      final day = DailyAggregator.byDay([
        _m(
          HealthMetricType.steps,
          5000,
          DateTime(2025, 1, 15, 12),
          unit: 'steps',
        ),
      ]).single;
      expect(day.primary.isManual, isTrue);
      expect(day.alternate, isNull);
    });

    test('several weight entries on one day: the latest one is displayed', () {
      final morning = _m(
        HealthMetricType.weight,
        72.0,
        DateTime(2025, 1, 15, 7),
      );
      final evening = _m(
        HealthMetricType.weight,
        72.6,
        DateTime(2025, 1, 15, 21),
      );
      final days = DailyAggregator.byDay([morning, evening]);

      expect(days, hasLength(1));
      expect(days.single.value, 72.6);
      // Same source, so it is not presented as a conflict.
      expect(days.single.alternate, isNull);
    });

    test('converts historical weights to the requested unit without '
        'changing the stored records', () {
      final kg = _m(HealthMetricType.weight, 80, DateTime(2025, 1, 10));
      final lb = _m(
        HealthMetricType.weight,
        176.4,
        DateTime(2025, 1, 14),
        unit: 'lb',
      );
      final days = DailyAggregator.byDay([kg, lb], weightUnit: WeightUnit.lb);

      expect(days.first.value, closeTo(176.37, 0.01)); // 80 kg in lb
      expect(days.last.value, 176.4);
      expect(kg.value, 80);
      expect(kg.unit, 'kg');
      expect(lb.unit, 'lb');

      final inKg = DailyAggregator.byDay([kg, lb], weightUnit: WeightUnit.kg);
      expect(inKg.first.value, 80);
      expect(inKg.last.value, closeTo(80.0, 0.05));
    });

    test('groups by local day and sorts oldest first', () {
      final days = DailyAggregator.byDay([
        _m(HealthMetricType.weight, 71, DateTime(2025, 1, 14, 23, 30)),
        _m(HealthMetricType.weight, 70, DateTime(2025, 1, 13, 8)),
        _m(HealthMetricType.weight, 72, DateTime(2025, 1, 15, 0, 5)),
      ]);
      expect([for (final d in days) d.value], [70, 71, 72]);
    });
  });

  group('TrendCalculator', () {
    List<DailyValue> series(Map<int, double> byDayOfMonth) =>
        DailyAggregator.byDay([
          for (final e in byDayOfMonth.entries)
            _m(
              HealthMetricType.steps,
              e.value,
              DateTime(2025, 1, e.key, 12),
              unit: 'steps',
            ),
        ]);

    test('lastDays leaves gaps as null and ends today', () {
      final points = TrendCalculator.lastDays(
        series({13: 1000, 15: 3000}),
        today,
        4,
      );
      expect(points.map((p) => p.value), [null, 1000.0, null, 3000.0]);
      expect(points.last.start, today);
    });

    test('weekly blocks average the logged days only', () {
      final points = TrendCalculator.lastWeeks(
        series({15: 6000, 14: 4000, 5: 9000}),
        today,
        2,
      );
      expect(points.first.value, 9000); // Jan 2-8 holds Jan 5
      expect(points.last.value, 5000); // Jan 9-15: (6000 + 4000) / 2
    });

    test('compares this week with the previous week', () {
      final c = TrendCalculator.compare(
        series({15: 7000, 12: 5000, 8: 4000, 3: 2000}),
        today,
      );
      expect(c.currentAverage, 6000);
      expect(c.currentDays, 2);
      expect(c.currentTotal, 12000);
      expect(c.previousAverage, 3000); // Jan 2-8 holds Jan 8 and Jan 3
      expect(c.delta, closeTo(3000, 0.001));
    });

    test('has no delta when a week is empty', () {
      final c = TrendCalculator.compare(series({15: 7000}), today);
      expect(c.previousAverage, isNull);
      expect(c.delta, isNull);
    });
  });

  group('validators', () {
    test('steps are whole numbers in range', () {
      expect(HealthValidators.steps(''), isNotNull);
      expect(HealthValidators.steps('abc'), isNotNull);
      expect(HealthValidators.steps('1200.5'), isNotNull);
      expect(HealthValidators.steps('-1'), isNotNull);
      expect(HealthValidators.steps('100001'), isNotNull);
      expect(HealthValidators.steps('8,000'), isNotNull);
      expect(HealthValidators.steps('8000'), isNull);
    });

    test('decimals accept a comma', () {
      expect(HealthValidators.distanceKm('5,2'), isNull);
      expect(HealthValidators.distanceKm('501'), isNotNull);
      expect(HealthValidators.bodyFat('1'), isNotNull);
      expect(HealthValidators.bodyFat('18.5'), isNull);
      expect(HealthValidators.heightCm('99'), isNotNull);
      expect(HealthValidators.heightCm('175.5'), isNull);
    });

    test('sleep is hours and minutes up to 24 hours', () {
      expect(HealthValidators.sleep('', ''), isNotNull);
      expect(HealthValidators.sleep('7', '60'), isNotNull);
      expect(HealthValidators.sleep('24', '1'), isNotNull);
      expect(HealthValidators.sleep('7', '30'), isNull);
      expect(HealthValidators.sleep('', '45'), isNull);
      expect(HealthValidators.sleepMinutes('7', '30'), 450);
      expect(HealthValidators.sleepMinutes('', '45'), 45);
    });

    test('workout minutes', () {
      expect(HealthValidators.workoutMinutes('0'), isNotNull);
      expect(HealthValidators.workoutMinutes('45'), isNull);
      expect(HealthValidators.workoutMinutes('1441'), isNotNull);
    });
  });

  group('metric types', () {
    test('daily totals and measurements are told apart', () {
      expect(HealthMetricType.steps.isDailyTotal, isTrue);
      expect(HealthMetricType.sleepMinutes.isDailyTotal, isTrue);
      expect(HealthMetricType.weight.isDailyTotal, isFalse);
      expect(HealthMetricType.bodyFat.isDailyTotal, isFalse);
    });
  });

  group('workouts', () {
    Workout w(WorkoutType t, int minutes, DateTime at, {String? label}) =>
        Workout(
          id: ++_id,
          type: t,
          customLabel: label,
          durationMinutes: minutes,
          startedAt: at,
          source: MetricSource.manual,
        );

    test('custom label only applies to Other', () {
      expect(
        w(WorkoutType.other, 30, today, label: 'Climbing').displayName,
        'Climbing',
      );
      expect(w(WorkoutType.other, 30, today).displayName, 'Other');
      expect(w(WorkoutType.run, 30, today, label: 'x').displayName, 'Run');
    });

    test('weekly totals compare with the previous 7 days', () {
      final c = WorkoutStats.compare([
        w(WorkoutType.run, 30, DateTime(2025, 1, 15, 7)),
        w(WorkoutType.yoga, 45, DateTime(2025, 1, 9, 7)),
        w(WorkoutType.walk, 20, DateTime(2025, 1, 8, 7)),
        w(WorkoutType.swim, 60, DateTime(2024, 12, 1)),
      ], today);
      expect(c.current.count, 2);
      expect(c.current.minutes, 75);
      expect(c.previous.count, 1);
      expect(c.previous.minutes, 20);
    });
  });

  group('ChartScale', () {
    test('bars start at zero', () {
      final s = ChartScale.forValues([3, 9], startAtZero: true);
      expect(s.min, 0);
      expect(s.max, 9);
      expect(s.fraction(4.5), 0.5);
    });

    test('lines pad the range and survive a flat series', () {
      final flat = ChartScale.forValues([5, 5], startAtZero: false);
      expect(flat.max - flat.min, greaterThan(0));
      final s = ChartScale.forValues([70, 72], startAtZero: false);
      expect(s.min, lessThan(70));
      expect(s.max, greaterThan(72));
    });

    test('no values gives a usable scale', () {
      final s = ChartScale.forValues([], startAtZero: true);
      expect(s.max, greaterThan(s.min));
    });
  });
}
