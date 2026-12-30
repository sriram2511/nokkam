import 'package:drift/drift.dart';

import '../../core/utils/date_utils.dart';
import '../../domain/models/health_integration.dart';
import '../../domain/models/health_metric.dart';
import '../../domain/repositories/repositories.dart';
import '../../domain/services/sleep_day_resolver.dart';
import '../database/app_database.dart';
import 'drift_sleep_mapping.dart';

final _source = MetricSource.healthConnect.name;

/// externalId of the daily sleep total written before schema 9. Kept as
/// legacy data, and replaced only by a session-based total for the same day.
String _legacySleepExternalId(String day) => 'day:sleep:$day';

/// externalId of the daily sleep total derived from stored sessions.
String _sessionSleepExternalId(String day) => 'sleep-day:$day';

/// Writes records read from Health Connect. Matches rows by source and
/// externalId, so a record that is read twice is updated, not added twice.
class DriftHealthImportRepository implements HealthImportRepository {
  DriftHealthImportRepository(this._db);
  final AppDatabase _db;

  @override
  Future<int> upsertImported(ImportedHealthData data) {
    if (data.isEmpty) return Future.value(0);
    return _db.transaction(() async {
      var written = 0;
      for (final m in data.metrics) {
        final existing =
            await (_db.select(_db.healthMetrics)
                  ..where(
                    (r) =>
                        r.source.equals(_source) &
                        r.externalId.equals(m.externalId),
                  )
                  ..limit(1))
                .getSingleOrNull();
        if (existing == null) {
          await _db
              .into(_db.healthMetrics)
              .insert(
                HealthMetricsCompanion.insert(
                  type: m.type.name,
                  value: m.value,
                  unit: m.unit,
                  measuredAt: m.measuredAt,
                  source: Value(_source),
                  externalId: Value(m.externalId),
                  originApp: Value(m.originApp),
                ),
              );
        } else {
          await (_db.update(
            _db.healthMetrics,
          )..where((r) => r.id.equals(existing.id))).write(
            HealthMetricsCompanion(
              type: Value(m.type.name),
              value: Value(m.value),
              unit: Value(m.unit),
              measuredAt: Value(m.measuredAt),
              originApp: Value(m.originApp),
            ),
          );
        }
        written++;
      }
      for (final w in data.workouts) {
        final existing =
            await (_db.select(_db.workouts)
                  ..where(
                    (r) =>
                        r.source.equals(_source) &
                        r.externalId.equals(w.externalId),
                  )
                  ..limit(1))
                .getSingleOrNull();
        if (existing == null) {
          await _db
              .into(_db.workouts)
              .insert(
                WorkoutsCompanion.insert(
                  type: w.type.name,
                  customLabel: Value(w.customLabel),
                  durationMinutes: w.durationMinutes,
                  startedAt: w.startedAt,
                  source: Value(_source),
                  externalId: Value(w.externalId),
                  originApp: Value(w.originApp),
                ),
              );
        } else {
          await (_db.update(
            _db.workouts,
          )..where((r) => r.id.equals(existing.id))).write(
            WorkoutsCompanion(
              type: Value(w.type.name),
              customLabel: Value(w.customLabel),
              durationMinutes: Value(w.durationMinutes),
              startedAt: Value(w.startedAt),
              originApp: Value(w.originApp),
            ),
          );
        }
        written++;
      }
      final days = <String>{};
      for (final s in data.sleepSessions) {
        days.addAll(await _upsertSleepSession(s));
        written++;
      }
      for (final day in days) {
        await _refreshSleepDay(day);
      }
      return written;
    });
  }

  /// Returns the wake days this session belongs to now (and before, if it
  /// moved to another day), so their totals can be recomputed.
  Future<Set<String>> _upsertSleepSession(ImportedSleepSession s) async {
    final wakeDay = dayKey(s.endAt);
    final stages = encodeStages(s.stageMinutes);
    final existing =
        await (_db.select(_db.sleepSessions)
              ..where(
                (r) =>
                    r.source.equals(_source) &
                    r.externalId.equals(s.externalId),
              )
              ..limit(1))
            .getSingleOrNull();
    if (existing == null) {
      await _db
          .into(_db.sleepSessions)
          .insert(
            SleepSessionsCompanion.insert(
              source: Value(_source),
              externalId: s.externalId,
              originApp: Value(s.originApp),
              startAt: s.startAt,
              endAt: s.endAt,
              wakeDate: wakeDay,
              asleepMinutes: s.asleepMinutes,
              stages: Value(stages),
            ),
          );
      return {wakeDay};
    }
    await (_db.update(
      _db.sleepSessions,
    )..where((r) => r.id.equals(existing.id))).write(
      SleepSessionsCompanion(
        originApp: Value(s.originApp),
        startAt: Value(s.startAt),
        endAt: Value(s.endAt),
        wakeDate: Value(wakeDay),
        asleepMinutes: Value(s.asleepMinutes),
        stages: Value(stages),
      ),
    );
    return {wakeDay, existing.wakeDate};
  }

  @override
  Future<int> deleteImported(Iterable<String> externalIds) {
    final ids = externalIds.toSet().toList();
    if (ids.isEmpty) return Future.value(0);
    return _db.transaction(() async {
      final metrics = await (_db.delete(
        _db.healthMetrics,
      )..where((r) => r.source.equals(_source) & r.externalId.isIn(ids))).go();
      final workouts = await (_db.delete(
        _db.workouts,
      )..where((r) => r.source.equals(_source) & r.externalId.isIn(ids))).go();
      return metrics + workouts;
    });
  }

  @override
  Future<int> reconcileImported({
    required HealthDataKind kind,
    required DateTime from,
    required DateTime to,
    required Set<String> keep,
  }) {
    if (kind == HealthDataKind.sleep) {
      return _reconcileSleep(from: from, to: to, keep: keep);
    }
    final start = dateOnly(from);
    final end = DateTime(to.year, to.month, to.day + 1);
    final keepList = keep.toList();
    final metricType = kind.metricType;

    if (metricType != null) {
      return (_db.delete(_db.healthMetrics)..where(
            (r) =>
                r.source.equals(_source) &
                r.type.equals(metricType.name) &
                r.measuredAt.isBiggerOrEqualValue(start) &
                r.measuredAt.isSmallerThanValue(end) &
                (keepList.isEmpty
                    ? const Constant(true)
                    : r.externalId.isNotIn(keepList)),
          ))
          .go();
    }
    return (_db.delete(_db.workouts)..where(
          (r) =>
              r.source.equals(_source) &
              r.startedAt.isBiggerOrEqualValue(start) &
              r.startedAt.isSmallerThanValue(end) &
              (keepList.isEmpty
                  ? const Constant(true)
                  : r.externalId.isNotIn(keepList)),
        ))
        .go();
  }

  /// Removes stored sessions whose wake day is in [from, to] and that the
  /// provider no longer returned, then recomputes those days' totals.
  Future<int> _reconcileSleep({
    required DateTime from,
    required DateTime to,
    required Set<String> keep,
  }) {
    final fromKey = dayKey(from);
    final toKey = dayKey(to);
    final keepList = keep.toList();
    return _db.transaction(() async {
      final stale =
          await (_db.select(_db.sleepSessions)..where(
                (r) =>
                    r.source.equals(_source) &
                    r.wakeDate.isBiggerOrEqualValue(fromKey) &
                    r.wakeDate.isSmallerOrEqualValue(toKey) &
                    (keepList.isEmpty
                        ? const Constant(true)
                        : r.externalId.isNotIn(keepList)),
              ))
              .get();
      if (stale.isEmpty) return 0;
      await (_db.delete(
        _db.sleepSessions,
      )..where((r) => r.id.isIn([for (final s in stale) s.id]))).go();
      for (final day in stale.map((s) => s.wakeDate).toSet()) {
        await _refreshSleepDay(day);
      }
      return stale.length;
    });
  }

  /// Recomputes the daily sleep total for [day] from its stored sessions.
  ///
  /// With counted sessions, the total is stored under the session externalId
  /// and any legacy total for that day is removed, so the day is counted once.
  /// With none, the session total is removed. A legacy total is kept only when
  /// no session has ever been read for the day.
  Future<void> _refreshSleepDay(String day) async {
    final rows = await (_db.select(
      _db.sleepSessions,
    )..where((r) => r.wakeDate.equals(day))).get();
    final resolved = SleepDayResolver.resolve(
      rows.map(sleepSessionFromRow).toList(),
    );
    final main = resolved.main;
    final total = resolved.totalMinutes;
    final sessionId = _sessionSleepExternalId(day);

    if (main == null || total == null) {
      await (_db.delete(_db.healthMetrics)..where(
            (r) =>
                r.source.equals(_source) &
                r.type.equals(HealthMetricType.sleepMinutes.name) &
                r.externalId.equals(sessionId),
          ))
          .go();
      return;
    }

    final measuredAt = dayFromKey(day).add(const Duration(hours: 12));
    final existing =
        await (_db.select(_db.healthMetrics)
              ..where(
                (r) =>
                    r.source.equals(_source) &
                    r.type.equals(HealthMetricType.sleepMinutes.name) &
                    r.externalId.equals(sessionId),
              )
              ..limit(1))
            .getSingleOrNull();
    if (existing == null) {
      await _db
          .into(_db.healthMetrics)
          .insert(
            HealthMetricsCompanion.insert(
              type: HealthMetricType.sleepMinutes.name,
              value: total,
              unit: 'min',
              measuredAt: measuredAt,
              source: Value(_source),
              externalId: Value(sessionId),
              originApp: Value(main.originApp),
            ),
          );
    } else {
      await (_db.update(
        _db.healthMetrics,
      )..where((r) => r.id.equals(existing.id))).write(
        HealthMetricsCompanion(
          value: Value(total),
          measuredAt: Value(measuredAt),
          originApp: Value(main.originApp),
        ),
      );
    }

    await (_db.delete(_db.healthMetrics)..where(
          (r) =>
              r.source.equals(_source) &
              r.type.equals(HealthMetricType.sleepMinutes.name) &
              r.externalId.equals(_legacySleepExternalId(day)),
        ))
        .go();
  }
}
