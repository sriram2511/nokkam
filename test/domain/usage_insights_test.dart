import 'package:flutter_test/flutter_test.dart';
import 'package:nokkam/core/utils/date_utils.dart';
import 'package:nokkam/domain/models/screen_time.dart';
import 'package:nokkam/domain/models/usage_history.dart';
import 'package:nokkam/domain/services/usage_insights.dart';

// Made-up usage figures. Wednesday 15 January 2025 is "today".
final _today = DateTime(2025, 1, 15);
DateTime _d(int day, [int month = 1]) => DateTime(2025, month, day);

AppUsage _app(String pkg, int minutes, {int opens = 1}) => AppUsage(
  packageName: pkg,
  label: pkg.toUpperCase(),
  foreground: Duration(minutes: minutes),
  opens: opens,
);

UsageDay _day(
  DateTime day,
  List<AppUsage> apps, {
  UsageSnapshotSource source = UsageSnapshotSource.live,
}) => UsageDay(day: day, apps: apps, source: source);

void main() {
  group('summary figures', () {
    test('total, top app and opens are derived from the apps once', () {
      final s = ScreenTimeDailySummary.fromApps([
        _app('a', 30, opens: 4),
        _app('b', 90, opens: 2),
      ]);
      expect(s.total, const Duration(minutes: 120));
      expect(s.topAppLabel, 'B');
      expect(s.topAppDuration, const Duration(minutes: 90));
      expect(s.opens, 6);
      expect(s.apps.first.packageName, 'b');
    });

    test('screen-interactive time stays separate from foreground time', () {
      final s = ScreenTimeDailySummary.fromApps([
        _app('a', 30),
      ], screenInteractive: const Duration(minutes: 75));
      expect(s.total, const Duration(minutes: 30));
      expect(s.screenInteractive, const Duration(minutes: 75));
    });

    test('longest run is separate from the total', () {
      final s = ScreenTimeDailySummary.fromApps(
        [_app('a', 120)],
        longRuns: [
          UsageRun(
            packageName: 'a',
            label: 'A',
            start: DateTime(2025, 1, 15, 9),
            end: DateTime(2025, 1, 15, 9, 20),
          ),
          UsageRun(
            packageName: 'a',
            label: 'A',
            start: DateTime(2025, 1, 15, 12),
            end: DateTime(2025, 1, 15, 12, 45),
          ),
        ],
      );
      expect(s.longestRun, const Duration(minutes: 45));
      expect(s.total, const Duration(minutes: 120));
    });

    test('an empty day has no top app and no longest run', () {
      final s = ScreenTimeDailySummary.fromApps(const []);
      expect(s.total, Duration.zero);
      expect(s.topAppLabel, isNull);
      expect(s.longestRun, isNull);
    });
  });

  group('daysToBackfill', () {
    test('asks for the six days before today when nothing is stored', () {
      final days = daysToBackfill(_today, const {});
      expect(days.length, usageBackfillDays);
      expect(days.first, _d(9));
      expect(days.last, _d(14));
    });

    test('skips days already read from Android', () {
      final days = daysToBackfill(_today, {
        '2025-01-14': UsageSnapshotSource.android,
        '2025-01-13': UsageSnapshotSource.android,
      });
      expect(days, isNot(contains(_d(14))));
      expect(days, isNot(contains(_d(13))));
    });

    test('re-reads a day that only has a same-day snapshot', () {
      final days = daysToBackfill(_today, {
        '2025-01-14': UsageSnapshotSource.live,
      });
      expect(days, contains(_d(14)));
    });

    test('never asks for today or for days older than the limit', () {
      final days = daysToBackfill(_today, const {});
      expect(days, isNot(contains(_today)));
      expect(days.any((d) => d.isBefore(_d(9))), isFalse);
    });
  });

  group('dailySeries', () {
    test('marks days with no stored data as null, not zero', () {
      final series = dailySeries(
        [
          _day(_d(13), [_app('a', 60)]),
        ],
        _d(12),
        _d(14),
      );
      expect(series.map((p) => p.total), [
        null,
        const Duration(minutes: 60),
        null,
      ]);
    });

    test('covers every day in the range inclusive', () {
      expect(dailySeries(const [], _d(1), _d(7)).length, 7);
    });
  });

  group('weekly and monthly series', () {
    final days = [
      _day(_d(6), [_app('a', 60)]), // Mon of last week
      _day(_d(8), [_app('a', 120)]), // Wed of last week
      _day(_d(13), [_app('a', 30)]), // Mon this week
      _day(_d(15), [_app('a', 90)]), // Today
      _day(_d(20, 12), [_app('a', 100)]), // December
    ];

    test('weeks run Monday to Sunday and the current one ends today', () {
      final weeks = weeklySeries(days, _today, weeks: 3);
      expect(weeks.length, 3);
      expect(weeks.last.start, _d(13));
      expect(weeks.last.end, _today);
      expect(weeks[1].start, _d(6));
      expect(weeks[1].end, _d(12));
    });

    test('weekly average uses only days with data', () {
      final weeks = weeklySeries(days, _today, weeks: 2);
      expect(weeks[0].daysWithData, 2);
      expect(weeks[0].averagePerDay, const Duration(minutes: 90));
      expect(weeks[1].averagePerDay, const Duration(minutes: 60));
    });

    test('a week without data has no average', () {
      final weeks = weeklySeries(const [], _today, weeks: 1);
      expect(weeks.single.averagePerDay, isNull);
    });

    test(
      'months cover whole calendar months and the current one ends today',
      () {
        final months = monthlySeries(days, _today, months: 2);
        expect(months[0].start, DateTime(2024, 12, 1));
        expect(months[0].end, DateTime(2024, 12, 31));
        expect(months[1].start, DateTime(2025, 1, 1));
        expect(months[1].end, _today);
        expect(months[1].total, const Duration(minutes: 300));
      },
    );

    test('months wrap across a year boundary', () {
      final months = monthlySeries(const [], DateTime(2025, 2, 10), months: 3);
      expect(months.first.start, DateTime(2024, 12, 1));
    });
  });

  group('compareApps', () {
    final days = [
      _day(_d(8), [_app('a', 60), _app('b', 30)]),
      _day(_d(9), [_app('a', 40)]),
      _day(_d(14), [_app('a', 100), _app('c', 20)]),
      _day(_d(15), [_app('a', 80)]),
    ];

    test('averages per day with data and sorts by current usage', () {
      final r = compareApps(
        days,
        from: _d(14),
        to: _d(15),
        previousFrom: _d(8),
        previousTo: _d(9),
      );
      expect(r.first.packageName, 'a');
      expect(r.first.current, const Duration(minutes: 90));
      expect(r.first.previous, const Duration(minutes: 50));
      expect(r.first.change, const Duration(minutes: 40));
    });

    test('an app absent from the earlier period compares against zero', () {
      final r = compareApps(
        days,
        from: _d(14),
        to: _d(15),
        previousFrom: _d(8),
        previousTo: _d(9),
      );
      final c = r.firstWhere((x) => x.packageName == 'c');
      expect(c.previous, Duration.zero);
    });

    test('no earlier data means no comparison, not a drop to zero', () {
      final r = compareApps(
        days,
        from: _d(14),
        to: _d(15),
        previousFrom: _d(1),
        previousTo: _d(2),
      );
      expect(r.first.previous, isNull);
      expect(r.first.change, isNull);
    });

    test('an empty current period yields nothing', () {
      expect(
        compareApps(
          days,
          from: _d(20),
          to: _d(21),
          previousFrom: _d(8),
          previousTo: _d(9),
        ),
        isEmpty,
      );
    });
  });

  test('topApps sums time and opens across days', () {
    final apps = topApps([
      _day(_d(14), [_app('a', 10, opens: 2), _app('b', 50)]),
      _day(_d(15), [_app('a', 60, opens: 3)]),
    ]);
    expect(apps.first.packageName, 'a');
    expect(apps.first.foreground, const Duration(minutes: 70));
    expect(apps.first.opens, 5);
  });

  group('goal thresholds', () {
    GoalProgress p(int used, int target) => GoalProgress(
      used: Duration(minutes: used),
      target: Duration(minutes: target),
    );

    test('under, near and reached', () {
      expect(p(30, 100).status, GoalStatus.under);
      expect(p(79, 100).status, GoalStatus.under);
      expect(p(80, 100).status, GoalStatus.near);
      expect(p(99, 100).status, GoalStatus.near);
      expect(p(100, 100).status, GoalStatus.reached);
      expect(p(140, 100).status, GoalStatus.reached);
    });

    test('fraction is clamped for the bar', () {
      expect(p(50, 100).fraction, 0.5);
      expect(p(250, 100).fraction, 1);
      expect(p(0, 100).fraction, 0);
    });

    test('remaining and over', () {
      expect(p(70, 100).remaining, const Duration(minutes: 30));
      expect(p(70, 100).over, Duration.zero);
      expect(p(130, 100).remaining, Duration.zero);
      expect(p(130, 100).over, const Duration(minutes: 30));
    });

    test('daily goal uses the day total, an app goal uses that app only', () {
      final today = ScreenTimeDailySummary.fromApps([
        _app('a', 40),
        _app('b', 20),
      ]);
      expect(
        goalProgressFor(
          const UsageGoal(target: Duration(hours: 2)),
          today,
        ).used,
        const Duration(minutes: 60),
      );
      expect(
        goalProgressFor(
          const UsageGoal(packageName: 'a', target: Duration(hours: 1)),
          today,
        ).used,
        const Duration(minutes: 40),
      );
    });

    test('an app that was not used has zero progress', () {
      final today = ScreenTimeDailySummary.fromApps([_app('a', 40)]);
      expect(
        goalProgressFor(
          const UsageGoal(packageName: 'zzz', target: Duration(hours: 1)),
          today,
        ).used,
        Duration.zero,
      );
    });
  });

  group('aggregate cross-check', () {
    test('small differences are not mentioned', () {
      expect(
        aggregateDiffers(
          const Duration(minutes: 100),
          const Duration(minutes: 96),
        ),
        isFalse,
      );
    });

    test('a large difference is mentioned', () {
      expect(
        aggregateDiffers(
          const Duration(minutes: 100),
          const Duration(minutes: 60),
        ),
        isTrue,
      );
    });

    test('a missing aggregate is never mentioned', () {
      expect(aggregateDiffers(const Duration(minutes: 100), null), isFalse);
    });
  });

  group('alert settings', () {
    test('defaults are a 15 minute threshold and 2 minute break', () {
      const s = UsageAlertSettings();
      expect(s.thresholdMinutes, 15);
      expect(s.minBreakMinutes, 2);
      expect(s.ignoredPackages, isEmpty);
      expect(s.anyEnabled, isFalse);
    });

    test('validation rejects out-of-range and inverted values', () {
      String? v(int t, int b) =>
          UsageAlertSettings.validate(thresholdMinutes: t, minBreakMinutes: b);
      expect(v(15, 2), isNull);
      expect(v(4, 2), isNotNull);
      expect(v(181, 2), isNotNull);
      expect(v(15, 0), isNotNull);
      expect(v(15, 31), isNotNull);
      expect(v(10, 10), isNotNull);
      expect(v(5, 1), isNull);
    });

    test('the native copy carries settings and targets in minutes', () {
      final map = UsageMonitorConfig(
        settings: const UsageAlertSettings(
          continuousEnabled: true,
          thresholdMinutes: 20,
          ignoredPackages: {'maps', 'music'},
        ),
        goals: const [
          UsageGoal(target: Duration(hours: 3)),
          UsageGoal(packageName: 'video', target: Duration(minutes: 45)),
        ],
      ).toMap();
      expect(map['continuousEnabled'], true);
      expect(map['thresholdMin'], 20);
      expect(map['minBreakMin'], 2);
      expect(map['ignored'], ['maps', 'music']);
      expect(map['dailyTargetMin'], 180);
      expect(map['appTargetsMin'], {'video': 45});
    });

    test('with no daily target the native copy sends null', () {
      final map = const UsageMonitorConfig(settings: UsageAlertSettings())
          .toMap();
      expect(map['dailyTargetMin'], isNull);
      expect(map['appTargetsMin'], isEmpty);
    });
  });

  test('a goal keys on the package, or a fixed key for the daily total', () {
    expect(const UsageGoal(target: Duration(hours: 1)).key, UsageGoal.totalKey);
    expect(
      const UsageGoal(packageName: 'x', target: Duration(hours: 1)).key,
      'x',
    );
  });

  test('day keys round-trip for stored days', () {
    expect(parseDayKey(dayKey(_d(5))), _d(5));
  });
}
