import 'package:flutter/services.dart';

import '../../core/utils/date_utils.dart';
import '../../domain/models/screen_time.dart';
import '../../domain/models/usage_history.dart';
import '../../domain/repositories/repositories.dart';
import '../../domain/services/usage_insights.dart';
import '../platform/usage_channel.dart';

/// Reads usage through Android's UsageStatsManager (see MainActivity.kt). This
/// is the single path for every screen-time figure in the app. Each call
/// queries once on demand. Nothing runs in the background.
///
/// When [history] is given, each successful read also stores today's snapshot
/// and, once, the recent past days Android still holds. Storing is best
/// effort: a storage error never hides the usage that was just read.
class AndroidScreenTimeRepository implements ScreenTimeRepository {
  AndroidScreenTimeRepository({this._history, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final UsageHistoryRepository? _history;
  final DateTime Function() _clock;

  @override
  Future<ScreenTimeState> load() async {
    if (!isAndroidPlatform) return const ScreenTimeUnsupported();
    try {
      final granted =
          await usageChannel.invokeMethod<bool>('hasPermission') ?? false;
      if (!granted) return const ScreenTimePermissionMissing();

      final now = _clock();
      final today = dateOnly(now);
      final settings = await _settings();
      final past = await _daysToRead(today);

      final raw = await usageChannel.invokeListMethod<Object?>('getUsageDays', {
        'ranges': [for (final d in past) _range(d), _range(today)],
        'minBreakMs': settings.minBreak.inMilliseconds,
        'runThresholdMs': settings.threshold.inMilliseconds,
        'crossCheckLast': true,
      });
      final days = [
        for (final e in raw ?? const <Object?>[])
          if (e is Map) parseUsageDay(e.cast<String, Object?>(), now),
      ];
      if (days.isEmpty) return const ScreenTimeUnsupported();

      final todayResult = days.last;
      await _store(past, days.sublist(0, days.length - 1), todayResult, today);
      return ScreenTimeAvailable(todayResult.summary);
    } on MissingPluginException {
      return const ScreenTimeUnsupported();
    }
  }

  @override
  Future<void> openUsageAccessSettings() async {
    if (!isAndroidPlatform) return;
    await usageChannel.invokeMethod<void>('openSettings');
  }

  Future<UsageAlertSettings> _settings() async {
    try {
      return await _history?.getAlertSettings() ?? const UsageAlertSettings();
    } catch (_) {
      return const UsageAlertSettings();
    }
  }

  Future<List<DateTime>> _daysToRead(DateTime today) async {
    final history = _history;
    if (history == null) return const [];
    try {
      final stored = await history.snapshotSources(
        addDays(today, -usageBackfillDays),
        addDays(today, -1),
      );
      return daysToBackfill(today, stored);
    } catch (_) {
      return const [];
    }
  }

  Future<void> _store(
    List<DateTime> past,
    List<ParsedUsageDay> pastResults,
    ParsedUsageDay todayResult,
    DateTime today,
  ) async {
    final history = _history;
    if (history == null) return;
    try {
      for (var i = 0; i < pastResults.length; i++) {
        await history.saveDay(
          UsageDay(
            day: past[i],
            apps: pastResults[i].summary.apps,
            source: UsageSnapshotSource.android,
          ),
        );
      }
      await history.saveDay(
        UsageDay(day: today, apps: todayResult.summary.apps),
      );
    } catch (_) {
      // Keep showing what Android reported.
    }
  }

  static List<int> _range(DateTime day) => [
    day.millisecondsSinceEpoch,
    addDays(day, 1).millisecondsSinceEpoch,
  ];
}

/// One day as returned by the native `getUsageDays`.
class ParsedUsageDay {
  const ParsedUsageDay(this.summary);
  final ScreenTimeDailySummary summary;
}

/// Parses one native day map. Malformed entries are skipped, not fatal.
ParsedUsageDay parseUsageDay(Map<String, Object?> map, DateTime asOf) {
  Duration ms(Object? v) => Duration(milliseconds: (v as num?)?.toInt() ?? 0);
  DateTime at(Object? v) =>
      DateTime.fromMillisecondsSinceEpoch((v as num?)?.toInt() ?? 0);

  final apps = <AppUsage>[
    for (final a in (map['apps'] as List?) ?? const [])
      if (a is Map && a['pkg'] is String)
        AppUsage(
          packageName: a['pkg'] as String,
          label: (a['label'] as String?) ?? a['pkg'] as String,
          foreground: ms(a['ms']),
          opens: (a['opens'] as num?)?.toInt() ?? 0,
        ),
  ];
  final runs = <UsageRun>[
    for (final r in (map['runs'] as List?) ?? const [])
      if (r is Map && r['pkg'] is String)
        UsageRun(
          packageName: r['pkg'] as String,
          label: (r['label'] as String?) ?? r['pkg'] as String,
          start: at(r['startMs']),
          end: at(r['endMs']),
          ongoing: r['ongoing'] == true,
        ),
  ];
  final screen = map['screenMs'] as num?;
  final aggregate = map['aggregateMs'] as num?;
  return ParsedUsageDay(
    ScreenTimeDailySummary.fromApps(
      apps,
      screenInteractive: screen == null ? null : ms(screen),
      longRuns: runs,
      aggregateTotal: aggregate == null ? null : ms(aggregate),
      asOf: asOf,
    ),
  );
}
