import 'health_metric.dart';
import 'sleep.dart';
import 'workout.dart';

/// What the app can currently do with an external health data provider such as
/// Android Health Connect. Samsung Health and Galaxy Watch data reaches NOKKAM
/// through Health Connect, so one provider covers all of them.
enum HealthDataAvailability {
  /// The provider cannot be used on this platform (not Android).
  notSupported,

  /// Health Connect is not installed or not available on this device or
  /// profile. Android 13 and lower need the Health Connect app from Play.
  providerMissing,

  /// Health Connect is installed but must be updated before it can be used.
  providerUpdateRequired,

  /// The check itself failed, for example because Health Connect did not
  /// start. Checking again can succeed without restarting NOKKAM.
  checkFailed,

  /// The provider is usable but NOKKAM has no read access yet.
  permissionNeeded,

  /// At least one data kind is granted and can be read.
  ready,
}

/// The data NOKKAM reads from Health Connect. Each kind needs one read
/// permission and maps to one local record type.
enum HealthDataKind {
  steps('Steps'),
  distance('Distance'),
  calories('Calories burned'),
  sleep('Sleep'),
  weight('Weight'),
  bodyFat('Body fat'),
  workouts('Workouts');

  const HealthDataKind(this.label);

  final String label;

  /// Kinds that are re-read for the whole window on every sync. Steps,
  /// distance and calories are daily totals. Sleep is read as sessions, with
  /// the window extended one day back so overnight sessions are found.
  /// Weight, body fat and workouts use a changes token after the first sync.
  bool get isDailyTotal => switch (this) {
    steps || distance || calories || sleep => true,
    weight || bodyFat || workouts => false,
  };

  /// The local record type. Null for workouts, which have their own table.
  HealthMetricType? get metricType => switch (this) {
    steps => HealthMetricType.steps,
    distance => HealthMetricType.distance,
    calories => HealthMetricType.caloriesBurned,
    sleep => HealthMetricType.sleepMinutes,
    weight => HealthMetricType.weight,
    bodyFat => HealthMetricType.bodyFat,
    workouts => null,
  };
}

/// A measurement read from an external provider. It is converted to a stored
/// `HealthMetric` with `MetricSource.healthConnect` and its [externalId].
class ImportedMetric {
  const ImportedMetric({
    required this.type,
    required this.value,
    required this.unit,
    required this.measuredAt,
    required this.externalId,
    this.originApp,
  });

  final HealthMetricType type;
  final double value;
  final String unit;
  final DateTime measuredAt;
  final String externalId;

  /// Package or display name of the app that wrote the record, if known.
  final String? originApp;
}

class ImportedWorkout {
  const ImportedWorkout({
    required this.type,
    required this.durationMinutes,
    required this.startedAt,
    required this.externalId,
    this.customLabel,
    this.originApp,
  });

  final WorkoutType type;
  final int durationMinutes;
  final DateTime startedAt;
  final String externalId;

  /// Only used when [type] is [WorkoutType.other].
  final String? customLabel;
  final String? originApp;
}

/// A sleep session read from a provider, with its stages when it has them.
class ImportedSleepSession {
  const ImportedSleepSession({
    required this.externalId,
    required this.startAt,
    required this.endAt,
    this.originApp,
    this.stageMinutes,
  });

  final String externalId;
  final DateTime startAt;
  final DateTime endAt;
  final String? originApp;

  /// Minutes per stage. Null when the provider sent no stages for the session.
  final Map<SleepStage, double>? stageMinutes;

  /// Time asleep: the asleep stages when present, otherwise the session length.
  double get asleepMinutes {
    final stages = stageMinutes;
    if (stages != null) {
      var asleep = 0.0;
      for (final e in stages.entries) {
        if (e.key.isAsleep) asleep += e.value;
      }
      if (asleep > 0) return asleep;
    }
    return endAt.difference(startAt).inSeconds / 60;
  }
}

/// Everything read from a provider for a date range.
class ImportedHealthData {
  const ImportedHealthData({
    this.metrics = const [],
    this.workouts = const [],
    this.sleepSessions = const [],
  });

  final List<ImportedMetric> metrics;
  final List<ImportedWorkout> workouts;
  final List<ImportedSleepSession> sleepSessions;

  bool get isEmpty =>
      metrics.isEmpty && workouts.isEmpty && sleepSessions.isEmpty;

  Set<String> get externalIds => {
    for (final m in metrics) m.externalId,
    for (final w in workouts) w.externalId,
    for (final s in sleepSessions) s.externalId,
  };
}

/// One page of changes to record kinds since a changes token.
class HealthChangeBatch {
  const HealthChangeBatch({
    this.upserted = const ImportedHealthData(),
    this.deletedIds = const [],
    this.nextToken,
    this.hasMore = false,
    this.tokenExpired = false,
  });

  final ImportedHealthData upserted;
  final List<String> deletedIds;

  /// Token for the next page or the next sync. Null when the token expired.
  final String? nextToken;
  final bool hasMore;

  /// The token can no longer be used. Read the window again and start over.
  final bool tokenExpired;
}

/// What the Health page and Integrations page show about Health Connect.
class HealthConnectStatus {
  const HealthConnectStatus({
    required this.availability,
    this.grantedKinds = const {},
    this.lastSyncAt,
    this.lastError,
  });

  final HealthDataAvailability availability;
  final Set<HealthDataKind> grantedKinds;

  /// Local time of the last sync that read every granted kind. Null if none.
  final DateTime? lastSyncAt;

  /// Message from the last sync that failed. Cleared by a successful sync.
  final String? lastError;

  bool get isConnected => availability == HealthDataAvailability.ready;
}

/// Result of one sync.
class HealthSyncResult {
  const HealthSyncResult({
    required this.written,
    required this.removed,
    required this.syncedAt,
    required this.failedKinds,
  });

  /// Rows inserted or updated.
  final int written;

  /// Imported rows removed because the provider no longer has them.
  final int removed;

  /// Set only when every granted kind was read. Otherwise the last successful
  /// sync time stays where it was.
  final DateTime? syncedAt;
  final List<HealthDataKind> failedKinds;

  bool get complete => failedKinds.isEmpty;
}

/// A sync that cannot start or read, with a message safe to show the user.
class HealthSyncException implements Exception {
  const HealthSyncException(this.message);

  final String message;

  @override
  String toString() => message;
}
