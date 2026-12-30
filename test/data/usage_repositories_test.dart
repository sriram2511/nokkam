import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nokkam/core/utils/date_utils.dart';
import 'package:nokkam/data/database/app_database.dart';
import 'package:nokkam/data/repositories/android_screen_time_repository.dart';
import 'package:nokkam/data/repositories/android_usage_monitor_repository.dart';
import 'package:nokkam/data/repositories/drift_usage_repository.dart';
import 'package:nokkam/domain/models/screen_time.dart';
import 'package:nokkam/domain/models/usage_history.dart';

import '../helpers/fakes.dart';
import '../helpers/legacy_health_schema.dart';

// Made-up usage figures. "Today" is Wednesday 15 January 2025.
final _now = DateTime(2025, 1, 15, 14, 30);
DateTime _d(int day) => DateTime(2025, 1, day);

AppUsage _app(String pkg, int minutes, {int opens = 1}) => AppUsage(
  packageName: pkg,
  label: 'App $pkg',
  foreground: Duration(minutes: minutes),
  opens: opens,
);

UsageDay _day(
  int day,
  List<AppUsage> apps, {
  UsageSnapshotSource source = UsageSnapshotSource.live,
}) => UsageDay(day: _d(day), apps: apps, source: source);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('schema migration 5 to 6', () {
    Future<AppDatabase> openV5() async {
      final db = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            legacyHealthTablesSql.forEach(raw.execute);
            raw.execute('''
              CREATE TABLE app_settings (
                setting_key TEXT NOT NULL PRIMARY KEY,
                setting_value TEXT NOT NULL
              )
            ''');
            // A real schema 5 database also has foods (created in schema 3).
            raw.execute(
              'CREATE TABLE foods (id INTEGER PRIMARY KEY, name TEXT)',
            );
            raw.execute(
              "INSERT INTO app_settings VALUES ('theme_mode', 'dark'), "
              "('height_cm', '180.5')",
            );
            raw.execute('PRAGMA user_version = 5');
          },
        ),
      );
      addTearDown(db.close);
      return db;
    }

    test('reports the current schema version', () async {
      final db = await openV5();
      expect(db.schemaVersion, 9);
    });

    test('keeps existing settings untouched', () async {
      final db = await openV5();
      final rows = await db.select(db.appSettings).get();
      expect(
        {for (final r in rows) r.settingKey: r.settingValue},
        {'theme_mode': 'dark', 'height_cm': '180.5'},
      );
    });

    test('adds empty usage tables that accept data', () async {
      final db = await openV5();
      final repo = DriftUsageHistoryRepository(db);
      expect(await db.select(db.usageDaily).get(), isEmpty);
      expect(await db.select(db.usageGoals).get(), isEmpty);

      await repo.saveDay(_day(14, [_app('a', 10)]));
      await repo.saveGoal(const UsageGoal(target: Duration(hours: 2)));
      expect(await db.select(db.usageDaily).get(), hasLength(1));
      expect(await db.select(db.usageGoals).get(), hasLength(1));
    });

    test(
      'settings written by the usage module sit beside the old ones',
      () async {
        final db = await openV5();
        await DriftUsageHistoryRepository(
          db,
        ).saveAlertSettings(const UsageAlertSettings(continuousEnabled: true));
        final keys = (await db.select(db.appSettings).get())
            .map((r) => r.settingKey)
            .toSet();
        expect(keys, containsAll(['theme_mode', 'height_cm']));
        expect(keys.where((k) => k.startsWith('usage.')), isNotEmpty);
      },
    );
  });

  group('usage history', () {
    late AppDatabase db;
    late DriftUsageHistoryRepository repo;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      repo = DriftUsageHistoryRepository(db);
    });
    tearDown(() => db.close());

    test('stores a day and reads it back with per-app figures', () async {
      await repo.saveDay(_day(14, [_app('a', 30, opens: 3), _app('b', 90)]));
      final days = await repo.watchDays(_d(10), _d(15)).first;
      expect(days, hasLength(1));
      expect(days.single.day, _d(14));
      expect(days.single.total, const Duration(minutes: 120));
      expect(days.single.apps.first.packageName, 'b'); // most used first
      expect(days.single.apps.last.opens, 3);
    });

    test('watchDays honours the inclusive range and orders by day', () async {
      await repo.saveDay(_day(12, [_app('a', 10)]));
      await repo.saveDay(_day(14, [_app('a', 20)]));
      await repo.saveDay(_day(9, [_app('a', 30)]));
      final days = await repo.watchDays(_d(10), _d(14)).first;
      expect(days.map((d) => d.day), [_d(12), _d(14)]);
    });

    test('a bigger same-day read replaces the earlier one', () async {
      await repo.saveDay(_day(15, [_app('a', 10)]));
      await repo.saveDay(_day(15, [_app('a', 25), _app('b', 5)]));
      final day = (await repo.watchDays(_d(15), _d(15)).first).single;
      expect(day.total, const Duration(minutes: 30));
      expect(day.apps, hasLength(2));
    });

    test('a smaller read never shrinks a stored day', () async {
      await repo.saveDay(_day(15, [_app('a', 60)]));
      await repo.saveDay(_day(15, [_app('a', 5)]));
      final day = (await repo.watchDays(_d(15), _d(15)).first).single;
      expect(day.total, const Duration(minutes: 60));
    });

    test('an Android read replaces a same-day snapshot', () async {
      await repo.saveDay(_day(14, [_app('a', 40)]));
      await repo.saveDay(
        _day(14, [_app('a', 55)], source: UsageSnapshotSource.android),
      );
      final day = (await repo.watchDays(_d(14), _d(14)).first).single;
      expect(day.total, const Duration(minutes: 55));
      expect(day.source, UsageSnapshotSource.android);
    });

    test('a same-day snapshot never replaces an Android read', () async {
      await repo.saveDay(
        _day(14, [_app('a', 55)], source: UsageSnapshotSource.android),
      );
      await repo.saveDay(_day(14, [_app('a', 99)]));
      final day = (await repo.watchDays(_d(14), _d(14)).first).single;
      expect(day.total, const Duration(minutes: 55));
      expect(day.source, UsageSnapshotSource.android);
    });

    test(
      'a smaller Android read keeps the data but marks the day final',
      () async {
        await repo.saveDay(_day(14, [_app('a', 60)]));
        await repo.saveDay(
          _day(14, [_app('a', 20)], source: UsageSnapshotSource.android),
        );
        final day = (await repo.watchDays(_d(14), _d(14)).first).single;
        expect(day.total, const Duration(minutes: 60));
        expect(day.source, UsageSnapshotSource.android);
      },
    );

    test('saving an empty day stores nothing', () async {
      await repo.saveDay(_day(14, const []));
      expect(await repo.watchDays(_d(1), _d(31)).first, isEmpty);
      expect(await repo.watchHistoryStart().first, isNull);
    });

    test('snapshotSources reports how each day was stored', () async {
      await repo.saveDay(_day(13, [_app('a', 10)]));
      await repo.saveDay(
        _day(14, [_app('a', 10)], source: UsageSnapshotSource.android),
      );
      final sources = await repo.snapshotSources(_d(10), _d(15));
      expect(sources, {
        '2025-01-13': UsageSnapshotSource.live,
        '2025-01-14': UsageSnapshotSource.android,
      });
    });

    test('history starts on the earliest stored day', () async {
      expect(await repo.watchHistoryStart().first, isNull);
      await repo.saveDay(_day(12, [_app('a', 10)]));
      await repo.saveDay(_day(9, [_app('a', 10)]));
      expect(await repo.watchHistoryStart().first, _d(9));
    });

    test('known apps use the newest label and sort by name', () async {
      await repo.saveDay(
        _day(10, [
          const AppUsage(
            packageName: 'x',
            label: 'Old name',
            foreground: Duration(minutes: 5),
          ),
        ]),
      );
      await repo.saveDay(
        _day(12, [
          const AppUsage(
            packageName: 'x',
            label: 'New name',
            foreground: Duration(minutes: 5),
          ),
          _app('a', 5),
        ]),
      );
      final apps = await repo.watchKnownApps().first;
      expect(apps.map((a) => a.label), ['App a', 'New name']);
    });
  });

  group('usage targets', () {
    late AppDatabase db;
    late DriftUsageHistoryRepository repo;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      repo = DriftUsageHistoryRepository(db);
    });
    tearDown(() => db.close());

    test('saves a daily target and app targets, daily first', () async {
      await repo.saveGoal(
        const UsageGoal(
          packageName: 'v',
          appLabel: 'Video',
          target: Duration(minutes: 45),
        ),
      );
      await repo.saveGoal(const UsageGoal(target: Duration(hours: 3)));
      final goals = await repo.getGoals();
      expect(goals.first.isTotal, isTrue);
      expect(goals.first.target, const Duration(hours: 3));
      expect(goals.last.packageName, 'v');
      expect(goals.last.appLabel, 'Video');
    });

    test('saving again for the same app replaces the target', () async {
      const base = UsageGoal(packageName: 'v', target: Duration(minutes: 45));
      await repo.saveGoal(base);
      await repo.saveGoal(
        const UsageGoal(packageName: 'v', target: Duration(minutes: 20)),
      );
      final goals = await repo.getGoals();
      expect(goals, hasLength(1));
      expect(goals.single.target, const Duration(minutes: 20));
    });

    test('rejects targets outside 1 minute to 24 hours', () async {
      await expectLater(
        repo.saveGoal(const UsageGoal(target: Duration.zero)),
        throwsArgumentError,
      );
      await expectLater(
        repo.saveGoal(const UsageGoal(target: Duration(hours: 25))),
        throwsArgumentError,
      );
      expect(await repo.getGoals(), isEmpty);
    });

    test('deleting a target leaves history alone', () async {
      await repo.saveDay(_day(14, [_app('a', 10)]));
      await repo.saveGoal(
        const UsageGoal(packageName: 'a', target: Duration(minutes: 5)),
      );
      await repo.deleteGoal('a');
      expect(await repo.getGoals(), isEmpty);
      expect(await repo.watchDays(_d(14), _d(14)).first, hasLength(1));
    });
  });

  group('alert settings', () {
    late AppDatabase db;
    late DriftUsageHistoryRepository repo;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      repo = DriftUsageHistoryRepository(db);
    });
    tearDown(() => db.close());

    test('start with the spec defaults and an empty ignore list', () async {
      final s = await repo.getAlertSettings();
      expect(s.thresholdMinutes, 15);
      expect(s.minBreakMinutes, 2);
      expect(s.continuousEnabled, isFalse);
      expect(s.goalAlertsEnabled, isFalse);
      expect(s.ignoredPackages, isEmpty);
    });

    test('persist every field', () async {
      await repo.saveAlertSettings(
        const UsageAlertSettings(
          continuousEnabled: true,
          goalAlertsEnabled: true,
          thresholdMinutes: 25,
          minBreakMinutes: 3,
          ignoredPackages: {'maps', 'music'},
        ),
      );
      final s = await repo.getAlertSettings();
      expect(s.continuousEnabled, isTrue);
      expect(s.goalAlertsEnabled, isTrue);
      expect(s.thresholdMinutes, 25);
      expect(s.minBreakMinutes, 3);
      expect(s.ignoredPackages, {'maps', 'music'});
    });

    test('reject invalid timings and keep the old values', () async {
      await repo.saveAlertSettings(
        const UsageAlertSettings(thresholdMinutes: 20),
      );
      await expectLater(
        repo.saveAlertSettings(const UsageAlertSettings(thresholdMinutes: 3)),
        throwsArgumentError,
      );
      await expectLater(
        repo.saveAlertSettings(
          const UsageAlertSettings(thresholdMinutes: 10, minBreakMinutes: 10),
        ),
        throwsArgumentError,
      );
      expect((await repo.getAlertSettings()).thresholdMinutes, 20);
    });

    test('a corrupt stored value falls back to the defaults', () async {
      await repo.saveAlertSettings(const UsageAlertSettings());
      await (db.update(db.appSettings)
            ..where((s) => s.settingKey.equals('usage.threshold_min')))
          .write(const AppSettingsCompanion(settingValue: Value('abc')));
      await (db.update(db.appSettings)
            ..where((s) => s.settingKey.equals('usage.ignored_packages')))
          .write(const AppSettingsCompanion(settingValue: Value('{not json')));
      final s = await repo.getAlertSettings();
      expect(s.thresholdMinutes, 15);
      expect(s.ignoredPackages, isEmpty);
    });

    test('watching emits changes', () async {
      final emitted = <bool>[];
      final sub = repo.watchAlertSettings().listen(
        (s) => emitted.add(s.continuousEnabled),
      );
      await Future<void>.delayed(Duration.zero);
      await repo.saveAlertSettings(
        const UsageAlertSettings(continuousEnabled: true),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await sub.cancel();
      expect(emitted.first, isFalse);
      expect(emitted.last, isTrue);
    });
  });

  group('screen time repository', () {
    late FakeUsageHistoryRepository history;
    final calls = <MethodCall>[];
    late Object? Function(MethodCall) handler;

    setUp(() {
      history = FakeUsageHistoryRepository();
      calls.clear();
      handler = (_) => null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('com.example.nokkam/usage_stats'),
            (call) async {
              calls.add(call);
              return handler(call);
            },
          );
    });
    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('com.example.nokkam/usage_stats'),
            null,
          ),
    );

    Map<String, Object?> nativeDay(
      DateTime day, {
      List<Map<String, Object?>> apps = const [],
      int? screenMs,
      List<Map<String, Object?>> runs = const [],
      int? aggregateMs,
    }) => {
      'startMs': day.millisecondsSinceEpoch,
      'endMs': addDays(day, 1).millisecondsSinceEpoch,
      'apps': apps,
      'screenMs': screenMs,
      'runs': runs,
      'aggregateMs': aggregateMs,
    };

    Map<String, Object?> nativeApp(String pkg, int minutes, int opens) => {
      'pkg': pkg,
      'label': 'App $pkg',
      'ms': minutes * 60000,
      'opens': opens,
    };

    AndroidScreenTimeRepository repo() =>
        AndroidScreenTimeRepository(history: history, clock: () => _now);

    test('reports missing permission without reading usage', () async {
      handler = (c) => c.method == 'hasPermission' ? false : null;
      final state = await repo().load();
      expect(state, isA<ScreenTimePermissionMissing>());
      expect(calls.map((c) => c.method), ['hasPermission']);
      expect(history.days, isEmpty);
    });

    test(
      'parses totals, opens, screen time, runs and the cross-check',
      () async {
        handler = (c) {
          if (c.method == 'hasPermission') return true;
          if (c.method != 'getUsageDays') return null;
          final ranges = (c.arguments as Map)['ranges'] as List;
          return [
            for (var i = 0; i < ranges.length; i++)
              if (i == ranges.length - 1)
                nativeDay(
                  _d(15),
                  apps: [nativeApp('a', 30, 4), nativeApp('b', 90, 2)],
                  screenMs: 200 * 60000,
                  aggregateMs: 100 * 60000,
                  runs: [
                    {
                      'pkg': 'b',
                      'label': 'App b',
                      'startMs': DateTime(
                        2025,
                        1,
                        15,
                        10,
                      ).millisecondsSinceEpoch,
                      'endMs': DateTime(
                        2025,
                        1,
                        15,
                        10,
                        40,
                      ).millisecondsSinceEpoch,
                      'ongoing': false,
                    },
                  ],
                )
              else
                nativeDay(addDays(_d(15), i - ranges.length + 1)),
          ];
        };
        final state = await repo().load() as ScreenTimeAvailable;
        final s = state.summary;
        expect(s.total, const Duration(minutes: 120));
        expect(s.opens, 6);
        expect(s.topAppLabel, 'App b');
        expect(s.screenInteractive, const Duration(minutes: 200));
        expect(s.aggregateTotal, const Duration(minutes: 100));
        expect(s.longestRun, const Duration(minutes: 40));
        expect(s.longRuns.single.packageName, 'b');
      },
    );

    test('an absent screen total stays null, not zero', () async {
      handler = (c) {
        if (c.method == 'hasPermission') return true;
        final n = ((c.arguments as Map)['ranges'] as List).length;
        return [for (var i = 0; i < n; i++) nativeDay(_d(15))];
      };
      final s = (await repo().load() as ScreenTimeAvailable).summary;
      expect(s.screenInteractive, isNull);
      expect(s.aggregateTotal, isNull);
    });

    test('sends the break length and run threshold from settings', () async {
      history = FakeUsageHistoryRepository(
        settings: const UsageAlertSettings(
          thresholdMinutes: 25,
          minBreakMinutes: 4,
        ),
      );
      handler = (c) {
        if (c.method == 'hasPermission') return true;
        final n = ((c.arguments as Map)['ranges'] as List).length;
        return [for (var i = 0; i < n; i++) nativeDay(_d(15))];
      };
      await repo().load();
      final args =
          calls.firstWhere((c) => c.method == 'getUsageDays').arguments as Map;
      expect(args['minBreakMs'], 4 * 60000);
      expect(args['runThresholdMs'], 25 * 60000);
      expect(args['crossCheckLast'], true);
    });

    test('first load asks for today and the six days before it', () async {
      handler = (c) {
        if (c.method == 'hasPermission') return true;
        final n = ((c.arguments as Map)['ranges'] as List).length;
        return [for (var i = 0; i < n; i++) nativeDay(_d(15))];
      };
      await repo().load();
      final ranges =
          (calls.firstWhere((c) => c.method == 'getUsageDays').arguments
                  as Map)['ranges']
              as List;
      expect(ranges, hasLength(7));
      expect((ranges.last as List).first, _d(15).millisecondsSinceEpoch);
      expect((ranges.first as List).first, _d(9).millisecondsSinceEpoch);
    });

    test('stores today live and earlier days as Android reads', () async {
      handler = (c) {
        if (c.method == 'hasPermission') return true;
        final ranges = (c.arguments as Map)['ranges'] as List;
        return [
          for (var i = 0; i < ranges.length; i++)
            nativeDay(
              DateTime.fromMillisecondsSinceEpoch(
                (ranges[i] as List).first as int,
              ),
              apps: [nativeApp('a', 10 + i, 1)],
            ),
        ];
      };
      await repo().load();
      final today = history.days.firstWhere((d) => d.day == _d(15));
      expect(today.source, UsageSnapshotSource.live);
      final yesterday = history.days.firstWhere((d) => d.day == _d(14));
      expect(yesterday.source, UsageSnapshotSource.android);
      expect(history.days, hasLength(7));
    });

    test('a second load only asks for today once the past is stored', () async {
      history = FakeUsageHistoryRepository(
        days: [
          for (var d = 9; d <= 14; d++)
            _day(d, [_app('a', 10)], source: UsageSnapshotSource.android),
        ],
      );
      handler = (c) {
        if (c.method == 'hasPermission') return true;
        return [
          nativeDay(_d(15), apps: [nativeApp('a', 5, 1)]),
        ];
      };
      await repo().load();
      final ranges =
          (calls.firstWhere((c) => c.method == 'getUsageDays').arguments
                  as Map)['ranges']
              as List;
      expect(ranges, hasLength(1));
    });

    test('a storage failure does not hide the usage that was read', () async {
      handler = (c) {
        if (c.method == 'hasPermission') return true;
        final n = ((c.arguments as Map)['ranges'] as List).length;
        return [
          for (var i = 0; i < n; i++)
            nativeDay(_d(15), apps: [nativeApp('a', 12, 1)]),
        ];
      };
      final failing = AndroidScreenTimeRepository(
        history: _ThrowingHistory(),
        clock: () => _now,
      );
      final state = await failing.load();
      expect(state, isA<ScreenTimeAvailable>());
      expect(
        (state as ScreenTimeAvailable).summary.total,
        const Duration(minutes: 12),
      );
    });

    test('a native query error surfaces so the UI can offer a retry', () async {
      handler = (c) {
        if (c.method == 'hasPermission') return true;
        throw PlatformException(code: 'QUERY_FAILED', message: 'boom');
      };
      await expectLater(repo().load(), throwsA(isA<PlatformException>()));
    });

    test('works without a history store', () async {
      handler = (c) {
        if (c.method == 'hasPermission') return true;
        return [
          nativeDay(_d(15), apps: [nativeApp('a', 7, 1)]),
        ];
      };
      final state =
          await AndroidScreenTimeRepository(clock: () => _now).load()
              as ScreenTimeAvailable;
      expect(state.summary.total, const Duration(minutes: 7));
      final ranges =
          (calls.firstWhere((c) => c.method == 'getUsageDays').arguments
                  as Map)['ranges']
              as List;
      expect(ranges, hasLength(1));
    });

    test('a missing platform plugin is reported as unsupported', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('com.example.nokkam/usage_stats'),
            null,
          );
      expect(await repo().load(), isA<ScreenTimeUnsupported>());
    });

    test('opening settings calls the channel', () async {
      await repo().openUsageAccessSettings();
      expect(calls.single.method, 'openSettings');
    });

    test('parseUsageDay skips malformed entries', () {
      final parsed = parseUsageDay({
        'apps': [
          {'pkg': 'a', 'label': 'A', 'ms': 60000, 'opens': 1},
          {'label': 'no package'},
          'junk',
        ],
        'runs': [
          {'label': 'no package'},
        ],
      }, _now);
      expect(parsed.summary.apps, hasLength(1));
      expect(parsed.summary.longRuns, isEmpty);
    });
  });

  group('usage monitor repository', () {
    final calls = <MethodCall>[];
    late Object? Function(MethodCall) handler;

    setUp(() {
      calls.clear();
      handler = (_) => null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('com.example.nokkam/usage_stats'),
            (call) async {
              calls.add(call);
              return handler(call);
            },
          );
    });
    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('com.example.nokkam/usage_stats'),
            null,
          ),
    );

    test('sync sends the config map', () async {
      await AndroidUsageMonitorRepository().sync(
        const UsageMonitorConfig(
          settings: UsageAlertSettings(continuousEnabled: true),
          goals: [UsageGoal(target: Duration(hours: 1))],
        ),
      );
      expect(calls.single.method, 'syncConfig');
      final args = calls.single.arguments as Map;
      expect(args['continuousEnabled'], true);
      expect(args['dailyTargetMin'], 60);
    });

    test('maps notification access names', () async {
      final repo = AndroidUsageMonitorRepository();
      handler = (_) => 'granted';
      expect(await repo.notificationAccess(), NotificationAccess.granted);
      handler = (_) => 'denied';
      expect(await repo.notificationAccess(), NotificationAccess.denied);
      handler = (_) => 'blocked';
      expect(await repo.notificationAccess(), NotificationAccess.blocked);
      handler = (_) => 'something else';
      expect(await repo.notificationAccess(), NotificationAccess.blocked);
    });

    test('the permission prompt goes through the channel', () async {
      handler = (_) => 'granted';
      final r = await AndroidUsageMonitorRepository()
          .requestNotificationPermission();
      expect(r, NotificationAccess.granted);
      expect(calls.single.method, 'requestNotificationPermission');
    });

    test('status reads the last check and result', () async {
      handler = (_) => {
        'status': 'no_usage_access',
        'lastCheckAt': DateTime(2025, 1, 15, 9).millisecondsSinceEpoch,
      };
      final s = await AndroidUsageMonitorRepository().status();
      expect(s.status, 'no_usage_access');
      expect(s.lastCheckAt, DateTime(2025, 1, 15, 9));
    });

    test('status defaults to off when nothing has run', () async {
      handler = (_) => {'status': 'off', 'lastCheckAt': null};
      final s = await AndroidUsageMonitorRepository().status();
      expect(s.status, 'off');
      expect(s.lastCheckAt, isNull);
    });

    test('usage access is false when the plugin is missing', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('com.example.nokkam/usage_stats'),
            null,
          );
      expect(await AndroidUsageMonitorRepository().hasUsageAccess(), isFalse);
    });
  });
}

class _ThrowingHistory extends FakeUsageHistoryRepository {
  @override
  Future<void> saveDay(UsageDay day) async => throw StateError('disk full');
}
