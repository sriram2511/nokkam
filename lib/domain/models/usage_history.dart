import 'screen_time.dart';

/// Where a stored day came from.
///
/// [live] was taken on that same day, so it can be incomplete.
/// [android] was read after the day ended from Android's own retained events.
enum UsageSnapshotSource {
  live,
  android;

  static UsageSnapshotSource fromName(String? name) =>
      name == 'android' ? android : live;
}

/// One stored day of per-app usage. Days with no stored data do not exist as
/// a value; callers treat them as "no data", never as zero.
class UsageDay {
  const UsageDay({
    required this.day,
    required this.apps,
    this.source = UsageSnapshotSource.live,
  });

  /// Local calendar day at midnight.
  final DateTime day;
  final List<AppUsage> apps;
  final UsageSnapshotSource source;

  Duration get total =>
      apps.fold(Duration.zero, (sum, a) => sum + a.foreground);
  int get opens => apps.fold(0, (sum, a) => sum + a.opens);
}

/// A screen-time target. [packageName] is null for the daily total.
class UsageGoal {
  const UsageGoal({required this.target, this.packageName, this.appLabel});

  /// Key for the daily total target.
  static const totalKey = '__total__';

  final String? packageName;
  final String? appLabel;
  final Duration target;

  bool get isTotal => packageName == null;
  String get key => packageName ?? totalKey;
}

/// Alert settings. Defaults follow the module spec: a 15 minute threshold and
/// a 2 minute minimum break.
class UsageAlertSettings {
  const UsageAlertSettings({
    this.continuousEnabled = false,
    this.goalAlertsEnabled = false,
    this.thresholdMinutes = defaultThresholdMinutes,
    this.minBreakMinutes = defaultMinBreakMinutes,
    this.ignoredPackages = const {},
  });

  static const defaultThresholdMinutes = 15;
  static const defaultMinBreakMinutes = 2;
  static const minThresholdMinutes = 5;
  static const maxThresholdMinutes = 180;
  static const minBreakLowMinutes = 1;
  static const minBreakHighMinutes = 30;

  final bool continuousEnabled;
  final bool goalAlertsEnabled;
  final int thresholdMinutes;
  final int minBreakMinutes;

  /// Apps left out of continuous-usage alerts. Totals and goals still count them.
  final Set<String> ignoredPackages;

  bool get anyEnabled => continuousEnabled || goalAlertsEnabled;

  Duration get threshold => Duration(minutes: thresholdMinutes);
  Duration get minBreak => Duration(minutes: minBreakMinutes);

  UsageAlertSettings copyWith({
    bool? continuousEnabled,
    bool? goalAlertsEnabled,
    int? thresholdMinutes,
    int? minBreakMinutes,
    Set<String>? ignoredPackages,
  }) => UsageAlertSettings(
    continuousEnabled: continuousEnabled ?? this.continuousEnabled,
    goalAlertsEnabled: goalAlertsEnabled ?? this.goalAlertsEnabled,
    thresholdMinutes: thresholdMinutes ?? this.thresholdMinutes,
    minBreakMinutes: minBreakMinutes ?? this.minBreakMinutes,
    ignoredPackages: ignoredPackages ?? this.ignoredPackages,
  );

  /// Null when valid, otherwise a message for the user.
  static String? validate({
    required int thresholdMinutes,
    required int minBreakMinutes,
  }) {
    if (thresholdMinutes < minThresholdMinutes ||
        thresholdMinutes > maxThresholdMinutes) {
      return 'Choose a threshold from $minThresholdMinutes to '
          '$maxThresholdMinutes minutes.';
    }
    if (minBreakMinutes < minBreakLowMinutes ||
        minBreakMinutes > minBreakHighMinutes) {
      return 'Choose a break from $minBreakLowMinutes to '
          '$minBreakHighMinutes minutes.';
    }
    if (minBreakMinutes >= thresholdMinutes) {
      return 'The break must be shorter than the threshold.';
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is UsageAlertSettings &&
      other.continuousEnabled == continuousEnabled &&
      other.goalAlertsEnabled == goalAlertsEnabled &&
      other.thresholdMinutes == thresholdMinutes &&
      other.minBreakMinutes == minBreakMinutes &&
      other.ignoredPackages.length == ignoredPackages.length &&
      other.ignoredPackages.containsAll(ignoredPackages);

  @override
  int get hashCode => Object.hash(
    continuousEnabled,
    goalAlertsEnabled,
    thresholdMinutes,
    minBreakMinutes,
    Object.hashAllUnordered(ignoredPackages),
  );
}

/// What is pushed to the Android side, which may run with no Flutter engine.
class UsageMonitorConfig {
  const UsageMonitorConfig({required this.settings, this.goals = const []});

  final UsageAlertSettings settings;
  final List<UsageGoal> goals;

  Map<String, Object?> toMap() {
    final daily = goals.where((g) => g.isTotal).firstOrNull;
    return {
      'continuousEnabled': settings.continuousEnabled,
      'goalAlertsEnabled': settings.goalAlertsEnabled,
      'thresholdMin': settings.thresholdMinutes,
      'minBreakMin': settings.minBreakMinutes,
      'ignored': settings.ignoredPackages.toList()..sort(),
      'dailyTargetMin': daily?.target.inMinutes,
      'appTargetsMin': {
        for (final g in goals.where((g) => !g.isTotal))
          g.packageName!: g.target.inMinutes,
      },
    };
  }
}

/// Notification access as the Android side reports it.
enum NotificationAccess {
  granted,

  /// Not allowed yet, and Android will still show the permission prompt.
  denied,

  /// Off, and only the system settings can turn it on.
  blocked;

  static NotificationAccess fromName(String? name) => switch (name) {
    'granted' => granted,
    'denied' => denied,
    _ => blocked,
  };
}

/// What the last background check found.
class UsageMonitorStatus {
  const UsageMonitorStatus({this.status = 'off', this.lastCheckAt});

  /// One of: ok, off, no_usage_access, notifications_blocked, error.
  final String status;
  final DateTime? lastCheckAt;
}

/// An app that appeared in stored history, for pickers.
class KnownUsageApp {
  const KnownUsageApp({required this.packageName, required this.label});
  final String packageName;
  final String label;
}
