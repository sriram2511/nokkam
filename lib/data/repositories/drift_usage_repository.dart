import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/utils/date_utils.dart';
import '../../domain/models/screen_time.dart';
import '../../domain/models/usage_history.dart';
import '../../domain/repositories/repositories.dart';
import '../database/app_database.dart';

/// Stored daily usage, targets and alert settings.
class DriftUsageHistoryRepository implements UsageHistoryRepository {
  DriftUsageHistoryRepository(this._db);
  final AppDatabase _db;

  // Alert settings live in app_settings under these keys.
  static const _continuousKey = 'usage.continuous_enabled';
  static const _goalAlertsKey = 'usage.goal_alerts_enabled';
  static const _thresholdKey = 'usage.threshold_min';
  static const _breakKey = 'usage.min_break_min';
  static const _ignoredKey = 'usage.ignored_packages';

  @override
  Stream<List<UsageDay>> watchDays(DateTime from, DateTime to) {
    final query = _db.select(_db.usageDaily)
      ..where((r) => r.day.isBetweenValues(dayKey(from), dayKey(to)))
      ..orderBy([(r) => OrderingTerm.asc(r.day)]);
    return query.watch().map(_group);
  }

  List<UsageDay> _group(List<UsageDailyRow> rows) {
    final byDay = <String, List<UsageDailyRow>>{};
    for (final r in rows) {
      byDay.putIfAbsent(r.day, () => []).add(r);
    }
    final out = <UsageDay>[];
    for (final e in byDay.entries) {
      final day = parseDayKey(e.key);
      if (day == null) continue; // Ignore a malformed key rather than crash.
      out.add(
        UsageDay(
          day: day,
          source: UsageSnapshotSource.fromName(e.value.first.source),
          apps: [
            for (final r in e.value)
              AppUsage(
                packageName: r.packageName,
                label: r.appLabel,
                foreground: Duration(milliseconds: r.foregroundMs),
                opens: r.opens,
              ),
          ]..sort((a, b) => b.foreground.compareTo(a.foreground)),
        ),
      );
    }
    return out;
  }

  @override
  Future<Map<String, UsageSnapshotSource>> snapshotSources(
    DateTime from,
    DateTime to,
  ) async {
    final rows = await (_db.select(
      _db.usageDaily,
    )..where((r) => r.day.isBetweenValues(dayKey(from), dayKey(to)))).get();
    return {
      for (final r in rows) r.day: UsageSnapshotSource.fromName(r.source),
    };
  }

  @override
  Future<void> saveDay(UsageDay day) async {
    final key = dayKey(day.day);
    await _db.transaction(() async {
      final existing = await (_db.select(
        _db.usageDaily,
      )..where((r) => r.day.equals(key))).get();

      if (existing.isNotEmpty) {
        final existingSource = UsageSnapshotSource.fromName(
          existing.first.source,
        );
        if (existingSource == UsageSnapshotSource.android &&
            day.source == UsageSnapshotSource.live) {
          return;
        }
        final existingMs = existing.fold<int>(0, (s, r) => s + r.foregroundMs);
        if (day.total.inMilliseconds < existingMs) {
          // A smaller read is a partial one. Keep what we have, but a read
          // taken after the day ended still marks the day as final.
          if (day.source == UsageSnapshotSource.android) {
            await (_db.update(_db.usageDaily)..where((r) => r.day.equals(key)))
                .write(const UsageDailyCompanion(source: Value('android')));
          }
          return;
        }
      }
      if (day.apps.isEmpty) return;

      await (_db.delete(_db.usageDaily)..where((r) => r.day.equals(key))).go();
      await _db.batch((b) {
        b.insertAll(_db.usageDaily, [
          for (final a in day.apps)
            UsageDailyCompanion.insert(
              day: key,
              packageName: a.packageName,
              appLabel: a.label,
              foregroundMs: a.foreground.inMilliseconds,
              opens: Value(a.opens),
              source: Value(day.source.name),
            ),
        ]);
      });
    });
  }

  @override
  Stream<DateTime?> watchHistoryStart() {
    final minDay = _db.usageDaily.day.min();
    final query = _db.selectOnly(_db.usageDaily)..addColumns([minDay]);
    return query.watchSingle().map((row) => parseDayKey(row.read(minDay)));
  }

  @override
  Stream<List<KnownUsageApp>> watchKnownApps() {
    final query = _db.select(_db.usageDaily)
      ..orderBy([(r) => OrderingTerm.desc(r.day)]);
    return query.watch().map((rows) {
      final seen = <String, String>{};
      for (final r in rows) {
        seen.putIfAbsent(r.packageName, () => r.appLabel); // Newest first.
      }
      final apps = [
        for (final e in seen.entries)
          KnownUsageApp(packageName: e.key, label: e.value),
      ]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
      return apps;
    });
  }

  // Goals

  UsageGoal _goal(UsageGoalRow r) => UsageGoal(
    packageName: r.packageName,
    appLabel: r.appLabel,
    target: Duration(minutes: r.targetMinutes),
  );

  List<UsageGoal> _sortGoals(List<UsageGoalRow> rows) {
    final goals = rows.map(_goal).toList()
      ..sort((a, b) {
        if (a.isTotal != b.isTotal) return a.isTotal ? -1 : 1;
        return (a.appLabel ?? '').toLowerCase().compareTo(
          (b.appLabel ?? '').toLowerCase(),
        );
      });
    return goals;
  }

  @override
  Stream<List<UsageGoal>> watchGoals() =>
      _db.select(_db.usageGoals).watch().map(_sortGoals);

  @override
  Future<List<UsageGoal>> getGoals() async =>
      _sortGoals(await _db.select(_db.usageGoals).get());

  @override
  Future<void> saveGoal(UsageGoal goal) async {
    final minutes = goal.target.inMinutes;
    if (minutes < 1 || minutes > 24 * 60) {
      throw ArgumentError.value(
        goal.target,
        'target',
        'Choose a target from 1 minute to 24 hours.',
      );
    }
    await _db
        .into(_db.usageGoals)
        .insertOnConflictUpdate(
          UsageGoalsCompanion.insert(
            goalKey: goal.key,
            packageName: Value(goal.packageName),
            appLabel: Value(goal.appLabel),
            targetMinutes: minutes,
            updatedAt: DateTime.now(),
          ),
        );
  }

  @override
  Future<void> deleteGoal(String key) async {
    await (_db.delete(
      _db.usageGoals,
    )..where((g) => g.goalKey.equals(key))).go();
  }

  // Alert settings

  UsageAlertSettings _settings(List<AppSettingRow> rows) {
    final map = {for (final r in rows) r.settingKey: r.settingValue};
    var threshold =
        int.tryParse(map[_thresholdKey] ?? '') ??
        UsageAlertSettings.defaultThresholdMinutes;
    var minBreak =
        int.tryParse(map[_breakKey] ?? '') ??
        UsageAlertSettings.defaultMinBreakMinutes;
    // A stored value that no longer validates falls back to the defaults.
    if (UsageAlertSettings.validate(
          thresholdMinutes: threshold,
          minBreakMinutes: minBreak,
        ) !=
        null) {
      threshold = UsageAlertSettings.defaultThresholdMinutes;
      minBreak = UsageAlertSettings.defaultMinBreakMinutes;
    }
    var ignored = <String>{};
    try {
      final raw = map[_ignoredKey];
      if (raw != null) {
        ignored = (jsonDecode(raw) as List).whereType<String>().toSet();
      }
    } catch (_) {
      ignored = {};
    }
    return UsageAlertSettings(
      continuousEnabled: map[_continuousKey] == '1',
      goalAlertsEnabled: map[_goalAlertsKey] == '1',
      thresholdMinutes: threshold,
      minBreakMinutes: minBreak,
      ignoredPackages: ignored,
    );
  }

  SimpleSelectStatement<$AppSettingsTable, AppSettingRow> get _settingsQuery =>
      _db.select(_db.appSettings)..where((s) => s.settingKey.like('usage.%'));

  @override
  Stream<UsageAlertSettings> watchAlertSettings() =>
      _settingsQuery.watch().map(_settings);

  @override
  Future<UsageAlertSettings> getAlertSettings() async =>
      _settings(await _settingsQuery.get());

  @override
  Future<void> saveAlertSettings(UsageAlertSettings s) async {
    final error = UsageAlertSettings.validate(
      thresholdMinutes: s.thresholdMinutes,
      minBreakMinutes: s.minBreakMinutes,
    );
    if (error != null) throw ArgumentError(error);
    final ignored = s.ignoredPackages.toList()..sort();
    final values = {
      _continuousKey: s.continuousEnabled ? '1' : '0',
      _goalAlertsKey: s.goalAlertsEnabled ? '1' : '0',
      _thresholdKey: '${s.thresholdMinutes}',
      _breakKey: '${s.minBreakMinutes}',
      _ignoredKey: jsonEncode(ignored),
    };
    await _db.transaction(() async {
      for (final e in values.entries) {
        await _db
            .into(_db.appSettings)
            .insertOnConflictUpdate(
              AppSettingsCompanion.insert(
                settingKey: e.key,
                settingValue: e.value,
              ),
            );
      }
    });
  }
}
