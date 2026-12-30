import 'package:flutter_test/flutter_test.dart';
import 'package:nokkam/core/utils/date_utils.dart';
import 'package:nokkam/domain/models/habit.dart';
import 'package:nokkam/domain/models/health_metric.dart';
import 'package:nokkam/domain/models/insights.dart';
import 'package:nokkam/domain/models/insights_range.dart';
import 'package:nokkam/domain/services/insights_engine.dart';
import 'package:nokkam/domain/services/insights_format.dart';

// Made-up fixtures. "Today" is Wednesday 15 January 2025.
final _today = DateTime(2025, 1, 15);
DateTime _d(int day, [int month = 1, int year = 2025]) =>
    DateTime(year, month, day);

/// Week range: current 9 to 15 Jan, previous 2 to 8 Jan.
final _week = InsightsRange.week(_today);

DayValue _v(int day, double value, [int month = 1, int year = 2025]) =>
    DayValue(_d(day, month, year), value);

/// The same value on each day from [from] to [to] in January 2025.
List<DayValue> _run(int from, int to, double value) => [
  for (var d = from; d <= to; d++) _v(d, value),
];

InsightsReport _build(
  InsightsRawData data, {
  InsightsRange? range,
  DateTime? today,
}) => InsightsEngine.build(
  data: data,
  range: range ?? _week,
  today: today ?? _today,
);

void main() {
  group('ranges', () {
    test('week is the last 7 days against the 7 before', () {
      expect(_week.current, DatePeriod(_d(9), _d(15)));
      expect(_week.previous, DatePeriod(_d(2), _d(8)));
      expect(_week.current.days, 7);
      expect(_week.previous.days, 7);
      expect(_week.span, DatePeriod(_d(2), _d(15)));
    });

    test('month is this calendar month so far against the previous one', () {
      final r = InsightsRange.month(_today);
      expect(r.current, DatePeriod(_d(1), _d(15)));
      expect(r.previous, DatePeriod(_d(1, 12, 2024), _d(31, 12, 2024)));
    });

    test('month handles a February previous month and a year boundary', () {
      final r = InsightsRange.month(DateTime(2024, 3, 10));
      expect(r.previous, DatePeriod(_d(1, 2, 2024), _d(29, 2, 2024)));
    });

    test('3 months is three calendar months against the three before', () {
      final r = InsightsRange.threeMonths(_today);
      expect(r.current, DatePeriod(_d(1, 11, 2024), _d(15)));
      expect(r.previous, DatePeriod(_d(1, 8, 2024), _d(31, 10, 2024)));
    });

    test('custom compares with the equal-length period just before', () {
      final r = InsightsRange.custom(_d(1), _d(10), _today);
      expect(r.current.days, 10);
      expect(r.previous, DatePeriod(_d(22, 12, 2024), _d(31, 12, 2024)));
      expect(r.previous.days, r.current.days);
    });

    test('custom accepts 12 months and rejects more', () {
      final from = addDays(_today, -365);
      expect(InsightsRange.custom(from, _today, _today).current.days, 366);
      expect(
        () => InsightsRange.custom(addDays(from, -1), _today, _today),
        throwsArgumentError,
      );
    });

    test('custom rejects a reversed range and one that ends after today', () {
      expect(
        () => InsightsRange.custom(_d(10), _d(5), _today),
        throwsArgumentError,
      );
      expect(
        () => InsightsRange.custom(_d(10), _d(16), _today),
        throwsArgumentError,
      );
    });

    test('a one-day custom range is valid', () {
      final r = InsightsRange.custom(_d(10), _d(10), _today);
      expect(r.current.days, 1);
      expect(r.previous, DatePeriod(_d(9), _d(9)));
    });

    test('buckets: daily to 31 days, weekly to 186, monthly beyond', () {
      expect(bucketFor(7), ChartBucket.day);
      expect(bucketFor(31), ChartBucket.day);
      expect(bucketFor(32), ChartBucket.week);
      expect(bucketFor(186), ChartBucket.week);
      expect(bucketFor(187), ChartBucket.month);
      expect(bucketFor(366), ChartBucket.month);
    });

    test('presets pick their buckets', () {
      expect(_week.bucket, ChartBucket.day);
      expect(InsightsRange.month(_today).bucket, ChartBucket.day);
      expect(InsightsRange.threeMonths(_today).bucket, ChartBucket.week);
    });

    test('weekly buckets are 7-day blocks with a shorter last block', () {
      final b = bucketsOf(DatePeriod(_d(1), _d(10)), ChartBucket.week);
      expect(b, [DatePeriod(_d(1), _d(7)), DatePeriod(_d(8), _d(10))]);
    });

    test('monthly buckets are calendar months cut to the range', () {
      final b = bucketsOf(
        DatePeriod(_d(20, 11, 2024), _d(10)),
        ChartBucket.month,
      );
      expect(b, [
        DatePeriod(_d(20, 11, 2024), _d(30, 11, 2024)),
        DatePeriod(_d(1, 12, 2024), _d(31, 12, 2024)),
        DatePeriod(_d(1), _d(10)),
      ]);
    });

    test('buckets cover every day exactly once', () {
      for (final bucket in ChartBucket.values) {
        final p = DatePeriod(_d(3, 11, 2024), _d(15));
        final total = bucketsOf(p, bucket).fold<int>(0, (s, b) => s + b.days);
        expect(total, p.days, reason: bucket.name);
      }
    });

    test('calendarDaysBetween counts calendar days', () {
      expect(calendarDaysBetween(_d(1), _d(15)), 14);
      expect(calendarDaysBetween(_d(15), _d(1)), -14);
      expect(
        calendarDaysBetween(DateTime(2025, 3, 8), DateTime(2025, 3, 10)),
        2,
      );
    });
  });

  group('compare', () {
    test('higher is better', () {
      final c = InsightsEngine.compare(
        120,
        100,
        MetricDirection.higherIsBetter,
      );
      expect(c.verdict, ChangeVerdict.improved);
      expect(c.delta, 20);
      expect(c.relative, closeTo(0.2, 1e-9));
      expect(
        InsightsEngine.compare(80, 100, MetricDirection.higherIsBetter).verdict,
        ChangeVerdict.declined,
      );
    });

    test('lower is better', () {
      expect(
        InsightsEngine.compare(80, 100, MetricDirection.lowerIsBetter).verdict,
        ChangeVerdict.improved,
      );
      expect(
        InsightsEngine.compare(120, 100, MetricDirection.lowerIsBetter).verdict,
        ChangeVerdict.declined,
      );
    });

    test('neutral never says improved or declined', () {
      expect(
        InsightsEngine.compare(120, 100, MetricDirection.neutral).verdict,
        ChangeVerdict.higher,
      );
      expect(
        InsightsEngine.compare(80, 100, MetricDirection.neutral).verdict,
        ChangeVerdict.lower,
      );
    });

    test('a change inside 5% is steady, at 5% included', () {
      expect(
        InsightsEngine.compare(
          105,
          100,
          MetricDirection.higherIsBetter,
        ).verdict,
        ChangeVerdict.steady,
      );
      expect(
        InsightsEngine.compare(
          105.1,
          100,
          MetricDirection.higherIsBetter,
        ).verdict,
        ChangeVerdict.improved,
      );
    });

    test('percentage metrics use a band in points', () {
      expect(
        InsightsEngine.compare(
          73,
          70,
          MetricDirection.higherIsBetter,
          absoluteTolerance: 3,
        ).verdict,
        ChangeVerdict.steady,
      );
      expect(
        InsightsEngine.compare(
          74,
          70,
          MetricDirection.higherIsBetter,
          absoluteTolerance: 3,
        ).verdict,
        ChangeVerdict.improved,
      );
    });

    test('a zero previous value has no relative change', () {
      final c = InsightsEngine.compare(10, 0, MetricDirection.higherIsBetter);
      expect(c.relative, isNull);
      expect(c.verdict, ChangeVerdict.improved);
    });
  });

  group('empty and thin data', () {
    test('no data at all', () {
      final r = _build(const InsightsRawData.empty());
      expect(r.hasAnyData, isFalse);
      for (final m in [
        r.habits,
        r.reading,
        r.sleep,
        r.steps,
        r.calories,
        r.nutritionLogging,
        r.calorieAdherence,
        r.screenTime,
      ]) {
        expect(m.current, isNull, reason: m.metric.name);
        expect(m.comparison, isNull);
        expect(m.gap, DataGap.none);
        expect(m.canChart, isFalse);
      }
      expect(r.weight.enough, isFalse);
      expect(r.weight.change, isNull);
      expect(r.workouts.hasData, isFalse);
      expect(r.milestones, isEmpty);
      expect(r.insights, isEmpty);
    });

    test('data only in the previous period does not count as data now', () {
      final r = _build(InsightsRawData(sleepMinutes: _run(2, 8, 420)));
      expect(r.hasAnyData, isFalse);
      expect(r.sleep.current, isNull);
      expect(r.sleep.previousDays, 7);
    });

    test('below the minimum there is no average', () {
      final r = _build(
        InsightsRawData(sleepMinutes: [_v(13, 400), _v(14, 420)]),
      );
      expect(r.hasAnyData, isTrue);
      expect(r.sleep.current, isNull);
      expect(r.sleep.currentDays, 2);
      expect(r.sleep.gap, DataGap.tooFew);
      expect(r.sleep.minDays, 3);
    });

    test('exactly the minimum gives an average', () {
      final r = _build(InsightsRawData(sleepMinutes: _run(13, 15, 420)));
      expect(r.sleep.current, isNotNull);
      expect(r.sleep.gap, isNull);
    });

    test('a figure with no previous data has no comparison', () {
      final r = _build(InsightsRawData(sleepMinutes: _run(11, 15, 420)));
      expect(r.sleep.current, isNotNull);
      expect(r.sleep.previous, isNull);
      expect(r.sleep.comparison, isNull);
      expect(r.insights, isEmpty);
    });

    test('a comparison needs the minimum in both periods', () {
      final two = _build(
        InsightsRawData(
          sleepMinutes: [..._run(11, 15, 420), _v(2, 400), _v(3, 400)],
        ),
      );
      expect(two.sleep.comparison, isNull);
      expect(two.sleep.previousDays, 2);

      final three = _build(
        InsightsRawData(
          sleepMinutes: [..._run(11, 15, 420), ..._run(2, 4, 400)],
        ),
      );
      expect(three.sleep.comparison, isNotNull);
    });
  });

  group('averages and missing days', () {
    test('sleep averages only nights with a record', () {
      final r = _build(
        InsightsRawData(sleepMinutes: [_v(9, 360), _v(11, 420), _v(15, 480)]),
      );
      expect(r.sleep.current!.value, 420);
      expect(r.sleep.current!.days, 3);
    });

    test('chart buckets without data stay null', () {
      final r = _build(
        InsightsRawData(sleepMinutes: [_v(9, 360), _v(11, 420), _v(15, 480)]),
      );
      expect(r.sleep.series, hasLength(7));
      expect(r.sleep.series.map((p) => p.value), [
        360,
        null,
        420,
        null,
        null,
        null,
        480,
      ]);
      expect(r.sleep.series.first.start, _d(9));
    });

    test('sleep is neutral: more sleep is higher, not improved', () {
      final r = _build(
        InsightsRawData(
          sleepMinutes: [..._run(11, 15, 480), ..._run(2, 6, 360)],
        ),
      );
      expect(r.sleep.direction, MetricDirection.neutral);
      expect(r.sleep.comparison!.verdict, ChangeVerdict.higher);
      expect(r.insights.where((i) => i.metric == InsightMetric.sleep), isEmpty);
    });

    test('today is left out of steps, calories and screen time', () {
      final r = _build(
        InsightsRawData(
          steps: [..._run(10, 14, 10000), _v(15, 100)],
          screenTimeMinutes: [..._run(10, 14, 120), _v(15, 5)],
          meals: [
            for (var d = 10; d <= 15; d++)
              MealDay(day: _d(d), meals: 2, calories: d == 15 ? 100 : 2000),
          ],
        ),
      );
      expect(r.steps.current!.value, 10000);
      expect(r.steps.current!.days, 5);
      expect(r.screenTime.current!.value, 120);
      expect(r.calories.current!.value, 2000);
      expect(r.steps.series.last.value, isNull);
    });

    test('today is kept for sleep, which is last night', () {
      final r = _build(
        InsightsRawData(sleepMinutes: [_v(13, 420), _v(14, 420), _v(15, 420)]),
      );
      expect(r.sleep.current!.days, 3);
    });

    test('steps and screen time have a direction, calories do not', () {
      final r = _build(const InsightsRawData.empty());
      expect(r.steps.direction, MetricDirection.higherIsBetter);
      expect(r.screenTime.direction, MetricDirection.lowerIsBetter);
      expect(r.calories.direction, MetricDirection.neutral);
      expect(r.habits.direction, MetricDirection.higherIsBetter);
    });
  });

  group('improvements and declines', () {
    InsightItem? item(InsightsReport r, InsightMetric m, InsightKind k) =>
        r.insights.where((i) => i.metric == m && i.kind == k).firstOrNull;

    test('more steps is an improvement', () {
      final r = _build(
        InsightsRawData(steps: [..._run(10, 14, 10000), ..._run(2, 5, 8000)]),
      );
      expect(r.steps.comparison!.verdict, ChangeVerdict.improved);
      final i = item(r, InsightMetric.steps, InsightKind.improvement)!;
      expect(i.title, 'Daily steps improved');
      expect(i.detail, contains('10,000 steps a day'));
      expect(i.detail, contains('8,000 steps a day'));
    });

    test('less screen time is an improvement, more is a decline', () {
      final down = _build(
        InsightsRawData(
          screenTimeMinutes: [..._run(10, 14, 120), ..._run(2, 5, 180)],
        ),
      );
      expect(
        item(down, InsightMetric.screenTime, InsightKind.improvement),
        isNotNull,
      );
      final up = _build(
        InsightsRawData(
          screenTimeMinutes: [..._run(10, 14, 240), ..._run(2, 5, 180)],
        ),
      );
      expect(
        item(up, InsightMetric.screenTime, InsightKind.decline),
        isNotNull,
      );
    });

    test('a steady figure produces no improvement or decline', () {
      final r = _build(
        InsightsRawData(steps: [..._run(10, 14, 10200), ..._run(2, 5, 10000)]),
      );
      expect(r.steps.comparison!.verdict, ChangeVerdict.steady);
      expect(r.insights.where((i) => i.metric == InsightMetric.steps), isEmpty);
    });

    test('nothing is reported when only one period has data', () {
      final r = _build(InsightsRawData(steps: _run(10, 14, 10000)));
      expect(r.insights, isEmpty);
    });
  });

  group('habits', () {
    final habit = Habit(id: 1, name: 'Read', startDate: _d(1, 12, 2024));
    Set<DateTime> days(Iterable<int> ds) => {for (final d in ds) _d(d)};

    test('completion is completed over scheduled days', () {
      final r = _build(
        InsightsRawData(
          habits: [habit],
          habitCompletions: {
            1: days([9, 10, 11, 12, 13]),
          },
        ),
      );
      expect(r.habits.current!.days, 7);
      expect(r.habits.current!.value, closeTo(5 / 7 * 100, 1e-9));
      expect(r.habits.series.map((p) => p.value), [
        100,
        100,
        100,
        100,
        100,
        0,
        0,
      ]);
    });

    test('a habit not yet started is not scheduled', () {
      final late = Habit(id: 2, name: 'Late', startDate: _d(13));
      final r = _build(
        InsightsRawData(
          habits: [late],
          habitCompletions: {
            2: days([13, 14]),
          },
        ),
      );
      // Scheduled 13, 14, 15: three days with data.
      expect(r.habits.current!.days, 3);
      expect(r.habits.current!.value, closeTo(2 / 3 * 100, 1e-9));
    });

    test('a weekday-only habit is not expected at the weekend', () {
      final weekdays = Habit(
        id: 3,
        name: 'Work',
        weekdayMask: maskFromWeekdays([1, 2, 3, 4, 5]),
        startDate: _d(1, 12, 2024),
      );
      final r = _build(InsightsRawData(habits: [weekdays]));
      // 9 to 15 Jan: Thursday to Wednesday, five weekdays.
      expect(r.habits.current!.days, 5);
    });

    test('no habits means no habit figure', () {
      final r = _build(const InsightsRawData.empty());
      expect(r.habits.current, isNull);
    });

    test('weekday pattern needs a month, enough days and a clear gap', () {
      final range = InsightsRange.custom(_d(12, 12, 2024), _d(15), _today);
      final done = <DateTime>{};
      for (var d = _d(12, 12, 2024); !d.isAfter(_d(15)); d = addDays(d, 1)) {
        if (d.weekday != DateTime.sunday) done.add(d);
      }
      final r = _build(
        InsightsRawData(habits: [habit], habitCompletions: {1: done}),
        range: range,
      );
      final pattern = r.insights.firstWhere(
        (i) => i.kind == InsightKind.consistency && i.title.contains('most on'),
      );
      expect(pattern.title, contains('Monday'));
      expect(pattern.title, contains('Sunday'));
      expect(pattern.detail, contains('100%'));
      expect(pattern.detail, contains('0%'));
    });

    test('no weekday pattern when every day is alike', () {
      final range = InsightsRange.custom(_d(12, 12, 2024), _d(15), _today);
      final done = <DateTime>{
        for (var d = _d(12, 12, 2024); !d.isAfter(_d(15)); d = addDays(d, 1)) d,
      };
      final r = _build(
        InsightsRawData(habits: [habit], habitCompletions: {1: done}),
        range: range,
      );
      expect(r.insights.where((i) => i.title.contains('most on')), isEmpty);
    });

    test('no weekday pattern in a short range', () {
      final done = {for (var d = 9; d <= 15; d++) _d(d)}
        ..remove(_d(12))
        ..remove(_d(5));
      final r = _build(
        InsightsRawData(habits: [habit], habitCompletions: {1: done}),
      );
      expect(r.insights.where((i) => i.title.contains('most on')), isEmpty);
    });
  });

  group('reading', () {
    test('pages per day count every day, days with data count sessions', () {
      final r = _build(
        InsightsRawData(
          reading: [
            ReadingDay(day: _d(9), pages: 20, sessions: 1),
            ReadingDay(day: _d(11), pages: 30, sessions: 2),
            ReadingDay(day: _d(13), pages: 20, sessions: 1),
          ],
        ),
      );
      expect(r.reading.current!.days, 3);
      expect(r.reading.current!.total, 70);
      expect(r.reading.current!.value, closeTo(10, 1e-9));
    });

    test('days without a session are gaps in the chart, not zero', () {
      final r = _build(
        InsightsRawData(
          reading: [
            ReadingDay(day: _d(9), pages: 20, sessions: 1),
            ReadingDay(day: _d(11), pages: 30, sessions: 1),
            ReadingDay(day: _d(13), pages: 10, sessions: 1),
          ],
        ),
      );
      expect(r.reading.series.map((p) => p.value), [
        20,
        null,
        30,
        null,
        10,
        null,
        null,
      ]);
    });

    test('two reading days are too few', () {
      final r = _build(
        InsightsRawData(
          reading: [
            ReadingDay(day: _d(9), pages: 20, sessions: 1),
            ReadingDay(day: _d(11), pages: 30, sessions: 1),
          ],
        ),
      );
      expect(r.reading.current, isNull);
      expect(r.reading.gap, DataGap.tooFew);
    });

    test('reading consistency counts days read', () {
      final r = _build(
        InsightsRawData(
          reading: [
            for (final d in [9, 10, 12, 14])
              ReadingDay(day: _d(d), pages: 10, sessions: 1),
          ],
        ),
      );
      final i = r.insights.firstWhere((i) => i.kind == InsightKind.consistency);
      expect(i.title, 'Read on 4 of 7 days');
    });

    test('reading goal is counted against its current value', () {
      final r = _build(
        InsightsRawData(
          readingDailyGoal: 15,
          reading: [
            ReadingDay(day: _d(9), pages: 20, sessions: 1),
            ReadingDay(day: _d(10), pages: 10, sessions: 1),
            ReadingDay(day: _d(11), pages: 15, sessions: 1),
          ],
        ),
      );
      final i = r.insights.firstWhere((i) => i.kind == InsightKind.goal);
      expect(i.title, 'Reading goal met on 2 of 7 days');
    });

    test('no reading goal means no goal item', () {
      final r = _build(
        InsightsRawData(
          reading: [
            for (final d in [9, 10, 11])
              ReadingDay(day: _d(d), pages: 10, sessions: 1),
          ],
        ),
      );
      expect(r.insights.where((i) => i.kind == InsightKind.goal), isEmpty);
    });
  });

  group('nutrition', () {
    List<MealDay> logged(Iterable<int> days, {double? kcal = 2000}) => [
      for (final d in days) MealDay(day: _d(d), meals: 2, calories: kcal),
    ];

    test('logging consistency is the share of days with a meal', () {
      final r = _build(InsightsRawData(meals: logged([9, 10, 11, 12, 14])));
      expect(r.nutritionLogging.current!.value, closeTo(5 / 7 * 100, 1e-9));
      expect(r.nutritionLogging.current!.days, 5);
      final i = r.insights.firstWhere(
        (i) => i.metric == InsightMetric.nutritionLogging,
      );
      expect(i.title, 'Meals logged on 5 of 7 days');
    });

    test('a meal with no calories still counts as a logged day', () {
      final r = _build(InsightsRawData(meals: logged([9, 10, 11], kcal: null)));
      expect(r.nutritionLogging.current!.days, 3);
      expect(r.calories.current, isNull);
    });

    test('consistency needs a range of at least 7 days', () {
      final range = InsightsRange.custom(_d(11), _d(15), _today);
      final r = _build(
        InsightsRawData(meals: logged([11, 12, 13, 14])),
        range: range,
      );
      expect(r.nutritionLogging.current, isNull);
      expect(r.nutritionLogging.gap, DataGap.tooFew);
    });

    test('month early in the month has too few days for consistency', () {
      final earlyToday = DateTime(2025, 1, 5);
      final r = _build(
        InsightsRawData(
          meals: [for (var d = 1; d <= 4; d++) MealDay(day: _d(d), meals: 1)],
        ),
        range: InsightsRange.month(earlyToday),
        today: earlyToday,
      );
      expect(r.nutritionLogging.current, isNull);
    });

    test('calories average days with calories only', () {
      final r = _build(
        InsightsRawData(
          meals: [
            MealDay(day: _d(10), meals: 1, calories: 1800),
            MealDay(day: _d(11), meals: 1, calories: 2200),
            MealDay(day: _d(12), meals: 1),
            MealDay(day: _d(13), meals: 1, calories: 2000),
          ],
        ),
      );
      expect(r.calories.current!.value, 2000);
      expect(r.calories.current!.days, 3);
    });

    test('adherence needs a target', () {
      final r = _build(InsightsRawData(meals: logged([10, 11, 12, 13])));
      expect(r.calorieAdherence.current, isNull);
      expect(r.calorieAdherence.gap, DataGap.none);
    });

    test('adherence counts days within 10% of the target', () {
      final r = _build(
        InsightsRawData(
          calorieTargets: [CalorieTarget(effectiveFrom: _d(1), calories: 2000)],
          meals: [
            MealDay(day: _d(9), meals: 1, calories: 2000),
            MealDay(day: _d(10), meals: 1, calories: 2200), // edge, in
            MealDay(day: _d(11), meals: 1, calories: 1800), // edge, in
            MealDay(day: _d(12), meals: 1, calories: 2201), // out
            MealDay(day: _d(13), meals: 1, calories: 1000), // out
          ],
        ),
      );
      expect(r.calorieAdherence.current!.days, 5);
      expect(r.calorieAdherence.current!.value, closeTo(60, 1e-9));
      final i = r.insights.firstWhere(
        (i) => i.metric == InsightMetric.calorieAdherence,
      );
      expect(i.title, contains('3 of 5 logged days'));
    });

    test('each day uses the target in effect on that day', () {
      final r = _build(
        InsightsRawData(
          calorieTargets: [
            CalorieTarget(effectiveFrom: _d(1), calories: 2000),
            CalorieTarget(effectiveFrom: _d(11), calories: 1500),
          ],
          meals: [
            MealDay(day: _d(9), meals: 1, calories: 2000), // in
            MealDay(day: _d(10), meals: 1, calories: 2000), // in
            MealDay(day: _d(11), meals: 1, calories: 2000), // out (1500)
            MealDay(day: _d(12), meals: 1, calories: 1500), // in
          ],
        ),
      );
      expect(r.calorieAdherence.current!.value, closeTo(75, 1e-9));
    });

    test('a cleared target removes those days from adherence', () {
      final r = _build(
        InsightsRawData(
          calorieTargets: [
            CalorieTarget(effectiveFrom: _d(1), calories: 2000),
            CalorieTarget(effectiveFrom: _d(11)),
          ],
          meals: [
            MealDay(day: _d(9), meals: 1, calories: 2000),
            MealDay(day: _d(10), meals: 1, calories: 2000),
            MealDay(day: _d(11), meals: 1, calories: 900),
            MealDay(day: _d(12), meals: 1, calories: 900),
          ],
        ),
      );
      expect(r.calorieAdherence.current, isNull);
      expect(r.calorieAdherence.currentDays, 2);
    });

    test('a target that starts later does not apply to earlier days', () {
      final r = _build(
        InsightsRawData(
          calorieTargets: [
            CalorieTarget(effectiveFrom: _d(12), calories: 2000),
          ],
          meals: logged([9, 10, 11, 12, 13]),
        ),
      );
      expect(r.calorieAdherence.currentDays, 2);
    });

    test('today is not scored against the target', () {
      final r = _build(
        InsightsRawData(
          calorieTargets: [CalorieTarget(effectiveFrom: _d(1), calories: 2000)],
          meals: logged([11, 12, 13, 15]),
        ),
      );
      expect(r.calorieAdherence.currentDays, 3);
    });
  });

  group('screen time', () {
    test('history starting inside the period is noted', () {
      final r = _build(
        InsightsRawData(
          screenTimeStart: _d(12),
          screenTimeMinutes: _run(12, 14, 120),
        ),
      );
      expect(r.screenTime.note, 'Screen-time history starts on 12 Jan.');
    });

    test('no note when history covers both periods', () {
      final r = _build(
        InsightsRawData(
          screenTimeStart: _d(1),
          screenTimeMinutes: _run(10, 14, 120),
        ),
      );
      expect(r.screenTime.note, isNull);
    });

    test('target is checked on days with stored usage', () {
      final r = _build(
        InsightsRawData(
          screenTimeDailyTargetMinutes: 120,
          screenTimeMinutes: [
            _v(10, 100),
            _v(11, 120),
            _v(12, 150),
            _v(13, 90),
          ],
        ),
      );
      final i = r.insights.firstWhere((i) => i.kind == InsightKind.goal);
      expect(i.title, 'Screen-time target kept on 3 of 4 days');
    });

    test('target needs three days of data', () {
      final r = _build(
        InsightsRawData(
          screenTimeDailyTargetMinutes: 120,
          screenTimeMinutes: [_v(10, 100), _v(11, 100)],
        ),
      );
      expect(r.insights.where((i) => i.kind == InsightKind.goal), isEmpty);
    });
  });

  group('weight', () {
    test('no weight, one weight, two weights', () {
      expect(_build(const InsightsRawData.empty()).weight.entries, 0);

      final one = _build(InsightsRawData(weight: [_v(10, 72)])).weight;
      expect(one.entries, 1);
      expect(one.enough, isFalse);
      expect(one.change, isNull);

      final two = _build(InsightsRawData(weight: [_v(10, 72), _v(14, 71.2)]))
          .weight;
      expect(two.enough, isTrue);
      expect(two.first, 72);
      expect(two.last, 71.2);
      expect(two.change, closeTo(-0.8, 1e-9));
    });

    test('uses the first and last day, whatever the order given', () {
      final w = _build(
        InsightsRawData(weight: [_v(14, 71), _v(9, 73), _v(11, 72)]),
      ).weight;
      expect(w.first, 73);
      expect(w.last, 71);
    });

    test('only weights inside the period count', () {
      final w = _build(
        InsightsRawData(weight: [_v(3, 80), _v(10, 72), _v(14, 71)]),
      ).weight;
      expect(w.entries, 2);
      expect(w.first, 72);
    });

    test('keeps the unit it was given', () {
      final w = _build(
        InsightsRawData(
          weightUnit: WeightUnit.lb,
          weight: [_v(10, 160), _v(14, 158)],
        ),
      ).weight;
      expect(w.unit, WeightUnit.lb);
    });

    test('chart points stay null on days without a weight', () {
      final w = _build(InsightsRawData(weight: [_v(10, 72), _v(14, 71)]))
          .weight;
      expect(w.series, hasLength(7));
      expect(w.series.where((p) => p.value != null), hasLength(2));
      expect(w.canChart, isTrue);
    });
  });

  group('workouts', () {
    test('totals for the current period only', () {
      final r = _build(
        InsightsRawData(
          workouts: [
            WorkoutDay(day: _d(3), count: 5, minutes: 300),
            WorkoutDay(day: _d(10), count: 1, minutes: 30),
            WorkoutDay(day: _d(12), count: 2, minutes: 70),
          ],
        ),
      );
      expect(r.workouts.count, 3);
      expect(r.workouts.minutes, 100);
      expect(r.workouts.activeDays, 2);
    });
  });

  group('milestones', () {
    final habit = Habit(id: 1, name: 'Stretch', startDate: _d(1, 12, 2024));

    test('longest habit streak inside the period', () {
      final r = _build(
        InsightsRawData(
          habits: [habit],
          habitCompletions: {
            1: {_d(9), _d(10), _d(11), _d(12), _d(14)},
          },
        ),
      );
      final m = r.milestones.firstWhere(
        (m) => m.kind == MilestoneKind.habitStreak,
      );
      expect(m.title, '4-day habit streak');
      expect(m.detail, contains('Stretch'));
    });

    test('a streak before the period is not counted', () {
      final r = _build(
        InsightsRawData(
          habits: [habit],
          habitCompletions: {
            1: {_d(1), _d(2), _d(3), _d(4), _d(5), _d(12)},
          },
        ),
      );
      expect(
        r.milestones.where((m) => m.kind == MilestoneKind.habitStreak),
        isEmpty,
      );
    });

    test('a streak of two is not a milestone', () {
      final r = _build(
        InsightsRawData(
          habits: [habit],
          habitCompletions: {
            1: {_d(9), _d(10)},
          },
        ),
      );
      expect(
        r.milestones.where((m) => m.kind == MilestoneKind.habitStreak),
        isEmpty,
      );
    });

    test('books completed in the period', () {
      final r = _build(
        InsightsRawData(
          booksCompleted: [
            CompletedBook(title: 'Book A', date: _d(10)),
            CompletedBook(title: 'Book B', date: _d(12)),
            CompletedBook(title: 'Old', date: _d(3)),
          ],
        ),
      );
      final m = r.milestones.firstWhere(
        (m) => m.kind == MilestoneKind.booksCompleted,
      );
      expect(m.title, '2 books completed');
      expect(m.detail, 'Book A, Book B');
    });

    test('a single book is singular, and long lists are shortened', () {
      final one = _build(
        InsightsRawData(
          booksCompleted: [CompletedBook(title: 'Solo', date: _d(10))],
        ),
      );
      expect(one.milestones.single.title, '1 book completed');

      final many = _build(
        InsightsRawData(
          booksCompleted: [
            for (var i = 0; i < 5; i++)
              CompletedBook(title: 'B$i', date: _d(10)),
          ],
        ),
      );
      expect(many.milestones.single.detail, 'B0, B1, B2 and 2 more');
    });

    test('goal milestones completed in the period', () {
      final r = _build(
        InsightsRawData(
          milestonesCompleted: [
            CompletedMilestone(
              title: 'Draft',
              goalTitle: 'Write',
              date: _d(11),
            ),
          ],
        ),
      );
      final m = r.milestones.firstWhere(
        (m) => m.kind == MilestoneKind.goalMilestones,
      );
      expect(m.title, '1 goal milestone completed');
      expect(m.detail, 'Write: Draft');
    });

    test('best step day', () {
      final r = _build(
        InsightsRawData(
          steps: [_v(9, 5000), _v(11, 12345), _v(13, 9000), _v(3, 20000)],
        ),
      );
      final m = r.milestones.firstWhere(
        (m) => m.kind == MilestoneKind.bestSteps,
      );
      expect(m.title, '12,345 steps in a day');
      expect(m.detail, 'Best day, 11 Jan');
    });

    test('nothing recorded means no milestones', () {
      expect(_build(const InsightsRawData.empty()).milestones, isEmpty);
      expect(_build(InsightsRawData(steps: [_v(9, 0)])).milestones, isEmpty);
    });
  });

  group('long ranges', () {
    test('3 months buckets weekly and keeps gaps', () {
      final range = InsightsRange.threeMonths(_today);
      final r = _build(
        InsightsRawData(
          sleepMinutes: [
            for (var d = 0; d < 20; d++)
              DayValue(addDays(_d(1, 12, 2024), d), 420),
          ],
        ),
        range: range,
      );
      expect(r.sleep.series.length, (range.current.days / 7).ceil());
      expect(r.sleep.series.where((p) => p.value == null), isNotEmpty);
      expect(r.sleep.series.where((p) => p.value != null).first.value, 420);
    });

    test('a 12-month custom range has one point per month', () {
      final range = InsightsRange.custom(addDays(_today, -365), _today, _today);
      final r = _build(
        InsightsRawData(sleepMinutes: _run(10, 14, 420)),
        range: range,
      );
      expect(range.bucket, ChartBucket.month);
      expect(r.sleep.series, hasLength(13));
      expect(r.sleep.series.where((p) => p.value != null), hasLength(1));
    });
  });

  group('formatting', () {
    test('values and deltas', () {
      expect(formatMetricValue(InsightMetric.habits, 71.6), '72%');
      expect(formatMetricValue(InsightMetric.sleep, 450), '7h 30m');
      expect(formatMetricValue(InsightMetric.steps, 8200), '8,200');
      expect(formatMetricValue(InsightMetric.reading, 12.5), '12.5 pages');
      expect(formatMetricPerDay(InsightMetric.screenTime, 125), '2h 05m a day');
      expect(formatMetricDelta(InsightMetric.habits, -6.2), '-6 pts');
      expect(formatMetricDelta(InsightMetric.steps, 520), '+520');
      expect(formatMetricDelta(InsightMetric.sleep, -25), '-25m');
    });

    test('period and bucket labels', () {
      expect(formatPeriod(_week.current, _today), '9 Jan \u2013 15 Jan');
      expect(
        formatPeriod(DatePeriod(_d(20, 12, 2024), _d(5)), _today),
        '20 Dec 2024 \u2013 5 Jan',
      );
      expect(
        formatBucketLabel(_d(6), ChartBucket.week, _today),
        'Week of 6 Jan',
      );
      expect(
        formatBucketLabel(_d(1, 12, 2024), ChartBucket.month, _today),
        'Dec 2024',
      );
    });
  });
}
