/// One app's usage for a day.
///
/// [foreground] is how long the app was the resumed app on screen.
/// [opens] counts times it came to the foreground. Android does not report
/// "launches", so this is derived from foreground events and is approximate.
class AppUsage {
  const AppUsage({
    required this.packageName,
    required this.label,
    required this.foreground,
    this.opens = 0,
  });

  final String packageName;
  final String label;
  final Duration foreground;
  final int opens;

  @override
  bool operator ==(Object other) =>
      other is AppUsage &&
      other.packageName == packageName &&
      other.label == label &&
      other.foreground == foreground &&
      other.opens == opens;

  @override
  int get hashCode => Object.hash(packageName, label, foreground, opens);
}

/// A stretch of one app with no break of at least the minimum break length.
/// This is not the same thing as the app's total for the day.
class UsageRun {
  const UsageRun({
    required this.packageName,
    required this.label,
    required this.start,
    required this.end,
    this.ongoing = false,
  });

  final String packageName;
  final String label;
  final DateTime start;
  final DateTime end;

  /// The app was still in the foreground when the data was read.
  final bool ongoing;

  Duration get duration => end.difference(start);
}

class ScreenTimeDailySummary {
  const ScreenTimeDailySummary({
    required this.total,
    this.topAppLabel,
    this.topAppDuration,
    this.apps = const [],
    this.screenInteractive,
    this.longRuns = const [],
    this.aggregateTotal,
    this.asOf,
  });

  /// Builds the summary from per-app usage, most used first. Every figure is
  /// derived here so the Dashboard and the Digital Wellbeing page agree.
  factory ScreenTimeDailySummary.fromApps(
    List<AppUsage> apps, {
    Duration? screenInteractive,
    List<UsageRun> longRuns = const [],
    Duration? aggregateTotal,
    DateTime? asOf,
  }) {
    final sorted = [...apps]
      ..sort((a, b) => b.foreground.compareTo(a.foreground));
    final total = sorted.fold(Duration.zero, (s, a) => s + a.foreground);
    final top = sorted.isEmpty ? null : sorted.first;
    return ScreenTimeDailySummary(
      total: total,
      topAppLabel: top?.label,
      topAppDuration: top?.foreground,
      apps: sorted,
      screenInteractive: screenInteractive,
      longRuns: longRuns,
      aggregateTotal: aggregateTotal,
      asOf: asOf,
    );
  }

  /// Foreground app time. Not the same as [screenInteractive].
  final Duration total;
  final String? topAppLabel;
  final Duration? topAppDuration;

  /// Per-app usage, most used first. Empty for callers that only had a total.
  final List<AppUsage> apps;

  /// Time the screen was on and interactive, whatever was showing. Null when
  /// Android gave no screen events.
  final Duration? screenInteractive;

  /// Continuous runs at or above the alert threshold. Separate from [total].
  final List<UsageRun> longRuns;

  /// Android's own daily aggregate (`queryUsageStats`), kept only as a
  /// cross-check. It is bucketed differently and is not expected to match.
  final Duration? aggregateTotal;

  /// When the data was read.
  final DateTime? asOf;

  /// App opens today. Approximate.
  int get opens => apps.fold(0, (s, a) => s + a.opens);

  Duration? get longestRun => longRuns.isEmpty
      ? null
      : longRuns.map((r) => r.duration).reduce((a, b) => a > b ? a : b);
}

sealed class ScreenTimeState {
  const ScreenTimeState();
}

/// The platform cannot provide usage data (not Android).
class ScreenTimeUnsupported extends ScreenTimeState {
  const ScreenTimeUnsupported();
}

/// Android Usage Access has not been granted.
class ScreenTimePermissionMissing extends ScreenTimeState {
  const ScreenTimePermissionMissing();
}

class ScreenTimeAvailable extends ScreenTimeState {
  const ScreenTimeAvailable(this.summary);
  final ScreenTimeDailySummary summary;
}
