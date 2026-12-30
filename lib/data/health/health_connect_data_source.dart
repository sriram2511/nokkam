import 'dart:io';

import 'package:flutter/services.dart';
import 'package:health/health.dart'
    show
        Health,
        HealthConnectSdkStatus,
        HealthDataPoint,
        HealthDataType,
        HealthDataUnit,
        HealthErrorCode,
        HealthPlatformException,
        HealthWorkoutActivityType,
        NumericHealthValue,
        WorkoutHealthValue;

import '../../core/utils/date_utils.dart';
import '../../domain/models/health_integration.dart';
import '../../domain/models/sleep.dart';
import '../../domain/models/workout.dart';
import '../../domain/repositories/repositories.dart';

/// Health Connect through the `health` package (CARP). Android only. Every
/// method here runs only when the user asks for it, and nothing here writes
/// to Health Connect.
class HealthConnectDataSource implements HealthDataSource {
  HealthConnectDataSource({Health? health}) : _health = health ?? Health();

  final Health _health;

  /// The start-up call. Cleared after a failure so the next call tries again.
  Future<void>? _configured;

  /// Android settings channel. Implemented in MainActivity.
  static const _channel = MethodChannel('com.example.nokkam/health');

  static const _dayInSeconds = 86400;

  /// The one Health Connect data type behind each kind. Each is requested
  /// with read access only.
  static const _types = <HealthDataKind, HealthDataType>{
    HealthDataKind.steps: HealthDataType.STEPS,
    HealthDataKind.distance: HealthDataType.DISTANCE_DELTA,
    HealthDataKind.calories: HealthDataType.TOTAL_CALORIES_BURNED,
    HealthDataKind.sleep: HealthDataType.SLEEP_SESSION,
    HealthDataKind.weight: HealthDataType.WEIGHT,
    HealthDataKind.bodyFat: HealthDataType.BODY_FAT_PERCENTAGE,
    HealthDataKind.workouts: HealthDataType.WORKOUT,
  };

  /// Sleep stage types. They are covered by the sleep read permission, so
  /// they need no separate request.
  static const _stageTypes = <HealthDataType, SleepStage>{
    HealthDataType.SLEEP_DEEP: SleepStage.deep,
    HealthDataType.SLEEP_LIGHT: SleepStage.light,
    HealthDataType.SLEEP_REM: SleepStage.rem,
    HealthDataType.SLEEP_AWAKE: SleepStage.awake,
    HealthDataType.SLEEP_ASLEEP: SleepStage.asleep,
    HealthDataType.SLEEP_IN_BED: SleepStage.inBed,
    HealthDataType.SLEEP_AWAKE_IN_BED: SleepStage.awakeInBed,
    HealthDataType.SLEEP_OUT_OF_BED: SleepStage.outOfBed,
    HealthDataType.SLEEP_UNKNOWN: SleepStage.unknown,
  };

  /// Units asked for explicitly, so the values match the stored unit.
  static const _units = <HealthDataType, HealthDataUnit>{
    HealthDataType.WEIGHT: HealthDataUnit.KILOGRAM,
    HealthDataType.BODY_FAT_PERCENTAGE: HealthDataUnit.PERCENT,
  };

  static const _workoutTypes = <HealthWorkoutActivityType, WorkoutType>{
    HealthWorkoutActivityType.WALKING: WorkoutType.walk,
    HealthWorkoutActivityType.RUNNING: WorkoutType.run,
    HealthWorkoutActivityType.BIKING: WorkoutType.cycle,
    HealthWorkoutActivityType.STRENGTH_TRAINING: WorkoutType.strength,
    HealthWorkoutActivityType.YOGA: WorkoutType.yoga,
    HealthWorkoutActivityType.SWIMMING: WorkoutType.swim,
  };

  /// Starts the plugin. A failure throws [HealthSyncException] and clears the
  /// saved start-up future, so the next call starts again without a restart.
  Future<Health> _ready() async {
    try {
      _configured ??= _health.configure();
      await _configured;
      return _health;
    } catch (_) {
      _configured = null;
      throw const HealthSyncException(
        'Health Connect could not start. Try again.',
      );
    }
  }

  @override
  Future<HealthDataAvailability> availability() async {
    if (!Platform.isAndroid) return HealthDataAvailability.notSupported;
    try {
      final health = await _ready();
      final status = await _guard(() => health.getHealthConnectSdkStatus());
      if (status ==
          HealthConnectSdkStatus.sdkUnavailableProviderUpdateRequired) {
        return HealthDataAvailability.providerUpdateRequired;
      }
      if (status != HealthConnectSdkStatus.sdkAvailable) {
        return HealthDataAvailability.providerMissing;
      }
      final granted = await grantedKinds();
      return granted.isEmpty
          ? HealthDataAvailability.permissionNeeded
          : HealthDataAvailability.ready;
    } on HealthSyncException {
      return HealthDataAvailability.checkFailed;
    }
  }

  @override
  Future<Set<HealthDataKind>> grantedKinds() async {
    if (!Platform.isAndroid) return {};
    final health = await _ready();
    final status = await _guard(() => health.getHealthConnectSdkStatus());
    if (status != HealthConnectSdkStatus.sdkAvailable) return {};
    final granted = <HealthDataKind>{};
    for (final entry in _types.entries) {
      final ok = await _guard(() => health.hasPermissions([entry.value]));
      if (ok == true) granted.add(entry.key);
    }
    return granted;
  }

  @override
  Future<void> requestAccess({Set<HealthDataKind>? kinds}) async {
    final health = await _ready();
    final types = [
      for (final entry in _types.entries)
        if (kinds == null || kinds.contains(entry.key)) entry.value,
    ];
    if (types.isEmpty) return;
    await _guard(() => health.requestAuthorization(types));
  }

  @override
  Future<void> revokeAccess() async {
    final health = await _ready();
    await _guard(() => health.revokePermissions());
  }

  @override
  Future<void> installProvider() async {
    final health = await _ready();
    await _guard(() => health.installHealthConnect());
  }

  @override
  Future<void> openProviderSettings() async {
    try {
      await _channel.invokeMethod<void>('openHealthConnectSettings');
    } on PlatformException {
      throw const HealthSyncException('Could not open Health Connect.');
    }
  }

  @override
  Future<ImportedHealthData> read({
    required HealthDataKind kind,
    required DateTime from,
    required DateTime to,
  }) async {
    final health = await _ready();
    final type = _types[kind]!;
    final start = dateOnly(from);
    final end = DateTime(to.year, to.month, to.day + 1);

    return _guard(() async {
      final granted = await health.hasPermissions([type]);
      // Without the permission, Health Connect can return an empty list for
      // record reads. Treating that as "no data" would delete imported rows,
      // so the read is refused here.
      if (granted != true) {
        throw HealthSyncException('${kind.label} permission is not granted.');
      }

      if (kind == HealthDataKind.sleep) {
        // A session that began the day before the window can end inside it.
        final lookBack = DateTime(start.year, start.month, start.day - 1);
        return _readSleep(health, from: lookBack, to: end);
      }

      if (kind.isDailyTotal) {
        final points = await health.getHealthIntervalDataFromTypes(
          startDate: start,
          endDate: end,
          types: [type],
          interval: _dayInSeconds,
        );
        return ImportedHealthData(
          metrics: [for (final p in points) ?_dailyMetric(kind, p)],
        );
      }

      final points = await health.getHealthDataFromTypes(
        types: [type],
        preferredUnits: _units,
        startTime: start,
        endTime: end,
      );
      return _toData(kind, points);
    });
  }

  /// Sleep sessions, each with the stages that belong to it when the source
  /// wrote any. A stage belongs to the session from the same app that it
  /// starts inside. Stages with no owner are dropped.
  Future<ImportedHealthData> _readSleep(
    Health health, {
    required DateTime from,
    required DateTime to,
  }) async {
    final sessions = await health.getHealthDataFromTypes(
      types: [HealthDataType.SLEEP_SESSION],
      startTime: from,
      endTime: to,
    );
    final stages = await health.getHealthDataFromTypes(
      types: _stageTypes.keys.toList(),
      startTime: from,
      endTime: to,
    );

    final stagesByOwner = <String, Map<SleepStage, double>>{};
    for (final stage in stages) {
      final name = _stageTypes[stage.type];
      if (name == null) continue;
      final owner = _ownerOf(stage, sessions);
      if (owner == null) continue;
      final minutes = stage.dateTo.difference(stage.dateFrom).inSeconds / 60;
      final perStage = stagesByOwner.putIfAbsent(owner, () => {});
      perStage[name] = (perStage[name] ?? 0) + minutes;
    }

    return ImportedHealthData(
      sleepSessions: [
        for (final s in sessions)
          if (s.dateTo.isAfter(s.dateFrom))
            ImportedSleepSession(
              externalId: s.uuid,
              startAt: s.dateFrom,
              endAt: s.dateTo,
              originApp: _originOf(s),
              stageMinutes: stagesByOwner[s.uuid],
            ),
      ],
    );
  }

  /// The session that [stage] belongs to: same app, and the stage starts
  /// inside it. Null when no session matches.
  static String? _ownerOf(
    HealthDataPoint stage,
    List<HealthDataPoint> sessions,
  ) {
    for (final s in sessions) {
      if (s.sourceName == stage.sourceName &&
          !stage.dateFrom.isBefore(s.dateFrom) &&
          stage.dateFrom.isBefore(s.dateTo)) {
        return s.uuid;
      }
    }
    return null;
  }

  @override
  Future<String?> createChangesToken(Set<HealthDataKind> kinds) async {
    final health = await _ready();
    final types = [
      for (final k in kinds)
        if (_types[k] != null) _types[k]!,
    ];
    if (types.isEmpty) return null;
    return _guard(() => health.getChangesToken(types: types));
  }

  @override
  Future<HealthChangeBatch> readChanges(String token) async {
    final health = await _ready();
    return _guard(() async {
      final response = await health.getChanges(changesToken: token);
      if (response == null || response.changesTokenExpired) {
        return const HealthChangeBatch(tokenExpired: true);
      }
      final upserted = _toData(null, response.upsertedDataPoints);
      return HealthChangeBatch(
        upserted: upserted,
        deletedIds: response.deletedRecordIds,
        nextToken: response.nextChangesToken.isEmpty
            ? null
            : response.nextChangesToken,
        hasMore: response.hasMore,
      );
    });
  }

  /// Converts points of record kinds. [kind] is null when the points can be of
  /// any record kind, as they are for changes.
  ImportedHealthData _toData(
    HealthDataKind? kind,
    List<HealthDataPoint> points,
  ) {
    final metrics = <ImportedMetric>[];
    final workouts = <ImportedWorkout>[];
    for (final p in points) {
      final pointKind = kind ?? _kindOf(p.type);
      if (pointKind == null || pointKind.isDailyTotal) continue;
      if (pointKind == HealthDataKind.workouts) {
        final w = _workout(p);
        if (w != null) workouts.add(w);
      } else {
        final m = _recordMetric(pointKind, p);
        if (m != null) metrics.add(m);
      }
    }
    return ImportedHealthData(metrics: metrics, workouts: workouts);
  }

  static HealthDataKind? _kindOf(HealthDataType type) {
    for (final entry in _types.entries) {
      if (entry.value == type) return entry.key;
    }
    return null;
  }

  /// One daily interval as a daily record. Zero or missing values are not
  /// stored, so a day without data has no row.
  ImportedMetric? _dailyMetric(HealthDataKind kind, HealthDataPoint p) {
    final value = p.value;
    if (value is! NumericHealthValue) return null;
    var amount = value.numericValue.toDouble();
    if (kind == HealthDataKind.distance) amount = amount / 1000;
    if (amount <= 0) return null;
    final day = dateOnly(p.dateFrom);
    return ImportedMetric(
      type: kind.metricType!,
      value: amount,
      unit: _unitOf(kind),
      // Noon keeps the day stable across time zone and DST edges.
      measuredAt: DateTime(day.year, day.month, day.day, 12),
      externalId: 'day:${kind.name}:${_dayKey(day)}',
      originApp: _originOf(p),
    );
  }

  ImportedMetric? _recordMetric(HealthDataKind kind, HealthDataPoint p) {
    final value = p.value;
    if (value is! NumericHealthValue) return null;
    return ImportedMetric(
      type: kind.metricType!,
      value: value.numericValue.toDouble(),
      unit: _unitOf(kind),
      measuredAt: p.dateFrom,
      externalId: p.uuid,
      originApp: _originOf(p),
    );
  }

  ImportedWorkout? _workout(HealthDataPoint p) {
    final value = p.value;
    if (value is! WorkoutHealthValue) return null;
    final minutes = p.dateTo.difference(p.dateFrom).inMinutes;
    final activity = value.workoutActivityType;
    final mapped = _workoutTypes[activity];
    return ImportedWorkout(
      type: mapped ?? WorkoutType.other,
      customLabel: mapped == null ? _humanize(activity.name) : null,
      durationMinutes: minutes < 1 ? 1 : minutes,
      startedAt: p.dateFrom,
      externalId: p.uuid,
      originApp: _originOf(p),
    );
  }

  /// The app that wrote a point, or null when the provider gave no name.
  static String? _originOf(HealthDataPoint p) {
    final name = p.sourceName.trim();
    return name.isEmpty ? null : name;
  }

  static String _unitOf(HealthDataKind kind) => switch (kind) {
    HealthDataKind.steps => 'steps',
    HealthDataKind.distance => 'km',
    HealthDataKind.calories => 'kcal',
    HealthDataKind.sleep => 'min',
    HealthDataKind.weight => 'kg',
    HealthDataKind.bodyFat => '%',
    HealthDataKind.workouts => '',
  };

  static String _dayKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static String _humanize(String enumName) {
    final text = enumName.toLowerCase().replaceAll('_', ' ');
    if (text.isEmpty) return 'Workout';
    return text[0].toUpperCase() + text.substring(1);
  }

  /// Turns package errors into messages that are safe to show.
  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on HealthSyncException {
      rethrow;
    } on HealthPlatformException catch (e) {
      throw HealthSyncException(_messageFor(e.errorCode));
    } catch (_) {
      throw const HealthSyncException('Health Connect returned an error.');
    }
  }

  static String _messageFor(HealthErrorCode code) => switch (code) {
    HealthErrorCode.rateLimitExceeded =>
      'Health Connect is busy. Try again later.',
    HealthErrorCode.permissionDenied =>
      'Health Connect did not allow this read. Check the permissions.',
    HealthErrorCode.unavailable =>
      'Health Connect is not responding. Try again later.',
    HealthErrorCode.notSupported =>
      'This data type is not available on this device.',
    _ => 'Health Connect returned an error.',
  };
}
