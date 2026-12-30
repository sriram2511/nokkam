import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/date_utils.dart';
import '../../../data/providers.dart';
import '../../../domain/models/usage_history.dart';
import '../../dashboard/providers/dashboard_providers.dart';

/// How far back history views can look. Months need the most.
const _historyWindowDays = 200;

final usageAlertSettingsProvider = StreamProvider<UsageAlertSettings>(
  (ref) => ref.watch(usageHistoryRepositoryProvider).watchAlertSettings(),
);

final usageGoalsProvider = StreamProvider<List<UsageGoal>>(
  (ref) => ref.watch(usageHistoryRepositoryProvider).watchGoals(),
);

final usageHistoryStartProvider = StreamProvider<DateTime?>(
  (ref) => ref.watch(usageHistoryRepositoryProvider).watchHistoryStart(),
);

final knownUsageAppsProvider = StreamProvider<List<KnownUsageApp>>(
  (ref) => ref.watch(usageHistoryRepositoryProvider).watchKnownApps(),
);

/// Stored days up to and including today. Updates when a snapshot is saved.
final usageHistoryDaysProvider = StreamProvider<List<UsageDay>>((ref) {
  final today = ref.watch(todayProvider);
  return ref
      .watch(usageHistoryRepositoryProvider)
      .watchDays(addDays(today, -_historyWindowDays), today);
});

final notificationAccessProvider =
    FutureProvider.autoDispose<NotificationAccess>(
      (ref) => ref.watch(usageMonitorRepositoryProvider).notificationAccess(),
    );

final monitorStatusProvider = FutureProvider.autoDispose<UsageMonitorStatus>(
  (ref) => ref.watch(usageMonitorRepositoryProvider).status(),
);

final usageAccessProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(usageMonitorRepositoryProvider).hasUsageAccess(),
);

/// Result of trying to turn an alert on.
enum AlertEnableResult {
  enabled,
  noUsageAccess,
  notificationsDenied,
  notificationsBlocked,
}

/// Changes to targets and alert settings. Every change is saved to the
/// database first, then copied to the Android side.
class WellbeingActions {
  WellbeingActions(this._ref);
  final Ref _ref;

  Future<void> _sync() async {
    final history = _ref.read(usageHistoryRepositoryProvider);
    final config = UsageMonitorConfig(
      settings: await history.getAlertSettings(),
      goals: await history.getGoals(),
    );
    await _ref.read(usageMonitorRepositoryProvider).sync(config);
    _ref.invalidate(monitorStatusProvider);
  }

  /// Notifications must be allowed before an alert turns on. The system
  /// prompt is shown only here, never on its own.
  Future<AlertEnableResult> _ensureCanNotify() async {
    final monitor = _ref.read(usageMonitorRepositoryProvider);
    if (!await monitor.hasUsageAccess()) return AlertEnableResult.noUsageAccess;
    var access = await monitor.notificationAccess();
    if (access == NotificationAccess.denied) {
      access = await monitor.requestNotificationPermission();
    }
    _ref.invalidate(notificationAccessProvider);
    return switch (access) {
      NotificationAccess.granted => AlertEnableResult.enabled,
      NotificationAccess.denied => AlertEnableResult.notificationsDenied,
      NotificationAccess.blocked => AlertEnableResult.notificationsBlocked,
    };
  }

  Future<UsageAlertSettings> _current() =>
      _ref.read(usageHistoryRepositoryProvider).getAlertSettings();

  Future<void> _save(UsageAlertSettings s) async {
    await _ref.read(usageHistoryRepositoryProvider).saveAlertSettings(s);
    await _sync();
  }

  Future<AlertEnableResult> setContinuousAlerts(bool on) async {
    if (on) {
      final ok = await _ensureCanNotify();
      if (ok != AlertEnableResult.enabled) return ok;
    }
    await _save((await _current()).copyWith(continuousEnabled: on));
    return AlertEnableResult.enabled;
  }

  Future<AlertEnableResult> setGoalAlerts(bool on) async {
    if (on) {
      final ok = await _ensureCanNotify();
      if (ok != AlertEnableResult.enabled) return ok;
    }
    await _save((await _current()).copyWith(goalAlertsEnabled: on));
    return AlertEnableResult.enabled;
  }

  /// Throws [ArgumentError] with a user-facing message when invalid.
  Future<void> setTimings({
    required int thresholdMinutes,
    required int minBreakMinutes,
  }) async {
    await _save(
      (await _current()).copyWith(
        thresholdMinutes: thresholdMinutes,
        minBreakMinutes: minBreakMinutes,
      ),
    );
  }

  Future<void> setIgnored(String packageName, {required bool ignored}) async {
    final s = await _current();
    final next = {...s.ignoredPackages};
    ignored ? next.add(packageName) : next.remove(packageName);
    await _save(s.copyWith(ignoredPackages: next));
  }

  Future<void> saveGoal(UsageGoal goal) async {
    await _ref.read(usageHistoryRepositoryProvider).saveGoal(goal);
    await _sync();
  }

  Future<void> deleteGoal(String key) async {
    await _ref.read(usageHistoryRepositoryProvider).deleteGoal(key);
    await _sync();
  }
}

final wellbeingActionsProvider = Provider<WellbeingActions>(
  WellbeingActions.new,
);
