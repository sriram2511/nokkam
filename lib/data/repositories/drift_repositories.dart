import 'package:drift/drift.dart';

import '../../core/utils/date_utils.dart';
import '../../domain/models/app_theme_mode.dart';
import '../../domain/models/user_preferences.dart';
import '../../domain/models/health_metric.dart';
import '../../domain/models/sleep.dart';
import '../../domain/models/workout.dart';
import '../../domain/repositories/repositories.dart';
import '../database/app_database.dart';
import 'drift_sleep_mapping.dart';

class DriftHealthRepository implements HealthRepository {
  DriftHealthRepository(this._db);
  final AppDatabase _db;

  SimpleSelectStatement<$HealthMetricsTable, HealthMetricRow> _byType(
    HealthMetricType type,
  ) {
    return _db.select(_db.healthMetrics)
      ..where((m) => m.type.equals(type.name))
      ..orderBy([
        (m) => OrderingTerm.desc(m.measuredAt),
        (m) => OrderingTerm.desc(m.id),
      ]);
  }

  @override
  Stream<HealthMetric?> watchLatest(HealthMetricType type) {
    final query = _byType(type)..limit(1);
    return query.watchSingleOrNull().map((r) => r == null ? null : _toModel(r));
  }

  @override
  Stream<List<HealthMetric>> watchRecent(
    HealthMetricType type, {
    int limit = 5,
  }) {
    final query = _byType(type)..limit(limit);
    return query.watch().map((rows) => rows.map(_toModel).toList());
  }

  HealthMetric _toModel(HealthMetricRow r) => HealthMetric(
    id: r.id,
    type: HealthMetricType.fromName(r.type) ?? HealthMetricType.weight,
    value: r.value,
    unit: r.unit,
    measuredAt: r.measuredAt,
    source: MetricSource.values.firstWhere(
      (s) => s.name == r.source,
      orElse: () => MetricSource.manual,
    ),
    externalId: r.externalId,
    originApp: r.originApp,
  );

  @override
  Future<int> addMetric({
    required HealthMetricType type,
    required double value,
    required String unit,
    required DateTime measuredAt,
    MetricSource source = MetricSource.manual,
    String? externalId,
  }) {
    return _db
        .into(_db.healthMetrics)
        .insert(
          HealthMetricsCompanion.insert(
            type: type.name,
            value: value,
            unit: unit,
            measuredAt: measuredAt,
            source: Value(source.name),
            externalId: Value(externalId),
          ),
        );
  }

  @override
  Stream<List<HealthMetric>> watchRange(
    HealthMetricType type, {
    required DateTime from,
    required DateTime to,
  }) {
    final start = dateOnly(from);
    final end = DateTime(to.year, to.month, to.day + 1);
    final query = _byType(type)
      ..where(
        (m) =>
            m.measuredAt.isBiggerOrEqualValue(start) &
            m.measuredAt.isSmallerThanValue(end),
      );
    return query.watch().map((rows) => rows.map(_toModel).toList());
  }

  @override
  Stream<List<SleepSession>> watchSleepSessions({
    required DateTime from,
    required DateTime to,
  }) {
    final query = _db.select(_db.sleepSessions)
      ..where(
        (s) =>
            s.wakeDate.isBiggerOrEqualValue(dayKey(from)) &
            s.wakeDate.isSmallerOrEqualValue(dayKey(to)),
      )
      ..orderBy([
        (s) => OrderingTerm.desc(s.endAt),
        (s) => OrderingTerm.desc(s.id),
      ]);
    return query.watch().map((rows) => rows.map(sleepSessionFromRow).toList());
  }

  @override
  Future<int> upsertDailyTotal({
    required HealthMetricType type,
    required DateTime day,
    required double value,
    required String unit,
  }) {
    final start = dateOnly(day);
    final end = DateTime(day.year, day.month, day.day + 1);
    return _db.transaction(() async {
      final existing =
          await (_db.select(_db.healthMetrics)
                ..where(
                  (m) =>
                      m.type.equals(type.name) &
                      m.source.equals(MetricSource.manual.name) &
                      m.measuredAt.isBiggerOrEqualValue(start) &
                      m.measuredAt.isSmallerThanValue(end),
                )
                ..orderBy([(m) => OrderingTerm.asc(m.id)])
                ..limit(1))
              .getSingleOrNull();
      if (existing != null) {
        await (_db.update(
          _db.healthMetrics,
        )..where((m) => m.id.equals(existing.id))).write(
          HealthMetricsCompanion(value: Value(value), unit: Value(unit)),
        );
        return existing.id;
      }
      return _db
          .into(_db.healthMetrics)
          .insert(
            HealthMetricsCompanion.insert(
              type: type.name,
              value: value,
              unit: unit,
              measuredAt: DateTime(day.year, day.month, day.day, 12),
            ),
          );
    });
  }

  @override
  Future<void> updateMetric(
    int id, {
    required double value,
    required String unit,
    required DateTime measuredAt,
  }) async {
    await (_db.update(_db.healthMetrics)..where((m) => m.id.equals(id))).write(
      HealthMetricsCompanion(
        value: Value(value),
        unit: Value(unit),
        measuredAt: Value(measuredAt),
      ),
    );
  }

  @override
  Future<void> deleteMetric(int id) async {
    await (_db.delete(_db.healthMetrics)..where((m) => m.id.equals(id))).go();
  }
}

class DriftWorkoutRepository implements WorkoutRepository {
  DriftWorkoutRepository(this._db);
  final AppDatabase _db;

  @override
  Stream<List<Workout>> watchRange({
    required DateTime from,
    required DateTime to,
  }) {
    final start = dateOnly(from);
    final end = DateTime(to.year, to.month, to.day + 1);
    final query = _db.select(_db.workouts)
      ..where(
        (w) =>
            w.startedAt.isBiggerOrEqualValue(start) &
            w.startedAt.isSmallerThanValue(end),
      )
      ..orderBy([
        (w) => OrderingTerm.desc(w.startedAt),
        (w) => OrderingTerm.desc(w.id),
      ]);
    return query.watch().map((rows) => rows.map(_toModel).toList());
  }

  Workout _toModel(WorkoutRow r) => Workout(
    id: r.id,
    type: WorkoutType.fromName(r.type),
    customLabel: r.customLabel,
    durationMinutes: r.durationMinutes,
    startedAt: r.startedAt,
    notes: r.notes,
    source: MetricSource.values.firstWhere(
      (s) => s.name == r.source,
      orElse: () => MetricSource.manual,
    ),
    externalId: r.externalId,
  );

  /// The custom label only applies to [WorkoutType.other].
  String? _label(WorkoutType type, String? label) =>
      type == WorkoutType.other ? _blankToNull(label) : null;

  @override
  Future<int> addWorkout({
    required WorkoutType type,
    String? customLabel,
    required int durationMinutes,
    required DateTime startedAt,
    String? notes,
  }) {
    return _db
        .into(_db.workouts)
        .insert(
          WorkoutsCompanion.insert(
            type: type.name,
            customLabel: Value(_label(type, customLabel)),
            durationMinutes: durationMinutes,
            startedAt: startedAt,
            notes: Value(_blankToNull(notes)),
          ),
        );
  }

  @override
  Future<void> updateWorkout(
    int id, {
    required WorkoutType type,
    String? customLabel,
    required int durationMinutes,
    required DateTime startedAt,
    String? notes,
  }) async {
    await (_db.update(_db.workouts)..where((w) => w.id.equals(id))).write(
      WorkoutsCompanion(
        type: Value(type.name),
        customLabel: Value(_label(type, customLabel)),
        durationMinutes: Value(durationMinutes),
        startedAt: Value(startedAt),
        notes: Value(_blankToNull(notes)),
      ),
    );
  }

  @override
  Future<void> deleteWorkout(int id) async {
    await (_db.delete(_db.workouts)..where((w) => w.id.equals(id))).go();
  }
}

class DriftSettingsRepository implements SettingsRepository {
  DriftSettingsRepository(this._db);
  final AppDatabase _db;

  static const _themeKey = 'theme_mode';
  static const _heightKey = 'height_cm';

  @override
  Stream<AppThemeMode> watchThemeMode() {
    final query = _db.select(_db.appSettings)
      ..where((s) => s.settingKey.equals(_themeKey));
    return query.watchSingleOrNull().map(
      (row) => AppThemeMode.fromName(row?.settingValue),
    );
  }

  @override
  Future<void> setThemeMode(AppThemeMode mode) async {
    await _db
        .into(_db.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            settingKey: _themeKey,
            settingValue: mode.name,
          ),
        );
  }

  @override
  Stream<double?> watchHeightCm() {
    final query = _db.select(_db.appSettings)
      ..where((s) => s.settingKey.equals(_heightKey));
    return query.watchSingleOrNull().map(
      (row) => row == null ? null : double.tryParse(row.settingValue),
    );
  }

  @override
  Future<void> setHeightCm(double? heightCm) async {
    if (heightCm == null) {
      await (_db.delete(
        _db.appSettings,
      )..where((s) => s.settingKey.equals(_heightKey))).go();
      return;
    }
    await _db
        .into(_db.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            settingKey: _heightKey,
            settingValue: heightCm.toString(),
          ),
        );
  }

  static const _booksKeyKey = 'google_books_api_key';

  @override
  Stream<String?> watchBooksApiKey() {
    final query = _db.select(_db.appSettings)
      ..where((s) => s.settingKey.equals(_booksKeyKey));
    return query.watchSingleOrNull().map(
      (row) => _blankToNull(row?.settingValue),
    );
  }

  @override
  Future<void> setBooksApiKey(String? key) async {
    final value = _blankToNull(key);
    if (value == null) {
      await (_db.delete(
        _db.appSettings,
      )..where((s) => s.settingKey.equals(_booksKeyKey))).go();
      return;
    }
    await _db
        .into(_db.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            settingKey: _booksKeyKey,
            settingValue: value,
          ),
        );
  }

  static const _displayNameKey = 'profile.display_name';
  static const _unitSystemKey = 'preferences.unit_system';
  static const _stepsTargetKey = 'goals.steps_daily';

  @override
  Stream<String?> watchDisplayName() {
    final query = _db.select(_db.appSettings)
      ..where((s) => s.settingKey.equals(_displayNameKey));
    return query.watchSingleOrNull().map(
      (row) => _blankToNull(row?.settingValue),
    );
  }

  @override
  Future<void> setDisplayName(String? name) =>
      _putOrRemove(_displayNameKey, _blankToNull(name));

  @override
  Stream<UnitSystem> watchUnitSystem() {
    final query = _db.select(_db.appSettings)
      ..where((s) => s.settingKey.equals(_unitSystemKey));
    return query.watchSingleOrNull().map(
      (row) => UnitSystem.fromName(row?.settingValue),
    );
  }

  @override
  Future<void> setUnitSystem(UnitSystem system) =>
      _putOrRemove(_unitSystemKey, system.name);

  @override
  Stream<int?> watchStepsTarget() {
    final query = _db.select(_db.appSettings)
      ..where((s) => s.settingKey.equals(_stepsTargetKey));
    return query.watchSingleOrNull().map(
      (row) => int.tryParse(row?.settingValue ?? ''),
    );
  }

  @override
  Future<void> setStepsTarget(int? steps) => _putOrRemove(
    _stepsTargetKey,
    steps == null || steps <= 0 ? null : '$steps',
  );

  /// Stores [value], or removes the key when [value] is null.
  Future<void> _putOrRemove(String key, String? value) async {
    if (value == null) {
      await (_db.delete(
        _db.appSettings,
      )..where((s) => s.settingKey.equals(key))).go();
      return;
    }
    await _db
        .into(_db.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion.insert(settingKey: key, settingValue: value),
        );
  }
}

String? _blankToNull(String? s) {
  final t = s?.trim();
  return (t == null || t.isEmpty) ? null : t;
}
