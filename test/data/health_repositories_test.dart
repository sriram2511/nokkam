import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nokkam/data/database/app_database.dart';
import 'package:nokkam/data/repositories/drift_repositories.dart';
import 'package:nokkam/domain/models/health_metric.dart';
import 'package:nokkam/domain/models/workout.dart';

import '../helpers/legacy_schema.dart';

void main() {
  // The migration test opens a second database on purpose.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late DriftHealthRepository health;
  final from = DateTime(2025, 1, 1);
  final to = DateTime(2025, 1, 31);

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    health = DriftHealthRepository(db);
  });
  tearDown(() => db.close());

  Future<List<HealthMetric>> range(HealthMetricType t) =>
      health.watchRange(t, from: from, to: to).first;

  group('daily totals', () {
    test('saving twice on the same day edits one entry', () async {
      final day = DateTime(2025, 1, 15);
      final id1 = await health.upsertDailyTotal(
        type: HealthMetricType.steps,
        day: day,
        value: 4000,
        unit: 'steps',
      );
      final id2 = await health.upsertDailyTotal(
        type: HealthMetricType.steps,
        day: day,
        value: 8200,
        unit: 'steps',
      );

      expect(id2, id1);
      final rows = await range(HealthMetricType.steps);
      expect(rows, hasLength(1));
      expect(rows.single.value, 8200);
      expect(rows.single.isManual, isTrue);
    });

    test('different days and different types stay separate', () async {
      await health.upsertDailyTotal(
        type: HealthMetricType.steps,
        day: DateTime(2025, 1, 15),
        value: 1,
        unit: 'steps',
      );
      await health.upsertDailyTotal(
        type: HealthMetricType.steps,
        day: DateTime(2025, 1, 16),
        value: 2,
        unit: 'steps',
      );
      await health.upsertDailyTotal(
        type: HealthMetricType.distance,
        day: DateTime(2025, 1, 15),
        value: 3.5,
        unit: 'km',
      );
      expect(await range(HealthMetricType.steps), hasLength(2));
      expect(await range(HealthMetricType.distance), hasLength(1));
    });

    test('never overwrites an imported entry', () async {
      final day = DateTime(2025, 1, 15);
      final importedId = await health.addMetric(
        type: HealthMetricType.steps,
        value: 9000,
        unit: 'steps',
        measuredAt: DateTime(2025, 1, 15, 6),
        source: MetricSource.healthConnect,
        externalId: 'hc-1',
      );
      await health.upsertDailyTotal(
        type: HealthMetricType.steps,
        day: day,
        value: 7000,
        unit: 'steps',
      );

      final rows = await range(HealthMetricType.steps);
      expect(rows, hasLength(2));
      final imported = rows.firstWhere((m) => m.id == importedId);
      expect(imported.value, 9000);
      expect(imported.source, MetricSource.healthConnect);
      expect(imported.externalId, 'hc-1');
      expect(rows.firstWhere((m) => m.id != importedId).value, 7000);
    });

    test('an entry can be deleted', () async {
      final id = await health.upsertDailyTotal(
        type: HealthMetricType.sleepMinutes,
        day: DateTime(2025, 1, 15),
        value: 450,
        unit: 'min',
      );
      await health.deleteMetric(id);
      expect(await range(HealthMetricType.sleepMinutes), isEmpty);
    });
  });

  group('measurements', () {
    test('weight and body fat keep several entries per day', () async {
      for (final (type, value, hour) in [
        (HealthMetricType.weight, 72.0, 7),
        (HealthMetricType.weight, 72.6, 21),
        (HealthMetricType.bodyFat, 18.5, 7),
        (HealthMetricType.bodyFat, 18.2, 21),
      ]) {
        await health.addMetric(
          type: type,
          value: value,
          unit: type == HealthMetricType.weight ? 'kg' : '%',
          measuredAt: DateTime(2025, 1, 15, hour),
        );
      }
      final weights = await range(HealthMetricType.weight);
      final fat = await range(HealthMetricType.bodyFat);
      expect(weights.map((m) => m.value), [72.6, 72.0]); // newest first
      expect(fat.map((m) => m.value), [18.2, 18.5]);
    });

    test(
      'watchRange includes the whole last day and excludes the next',
      () async {
        await health.addMetric(
          type: HealthMetricType.weight,
          value: 70,
          unit: 'kg',
          measuredAt: DateTime(2025, 1, 31, 23, 59),
        );
        await health.addMetric(
          type: HealthMetricType.weight,
          value: 71,
          unit: 'kg',
          measuredAt: DateTime(2025, 2, 1, 0, 1),
        );
        await health.addMetric(
          type: HealthMetricType.weight,
          value: 69,
          unit: 'kg',
          measuredAt: DateTime(2024, 12, 31, 23, 59),
        );
        expect((await range(HealthMetricType.weight)).map((m) => m.value), [
          70,
        ]);
      },
    );

    test('records in lb keep their original unit and value', () async {
      await health.addMetric(
        type: HealthMetricType.weight,
        value: 160.5,
        unit: 'lb',
        measuredAt: DateTime(2025, 1, 10, 8),
      );
      final stored = (await range(HealthMetricType.weight)).single;
      expect(stored.value, 160.5);
      expect(stored.unit, 'lb');
    });

    test('the dashboard latest query sees the new types too', () async {
      await health.addMetric(
        type: HealthMetricType.weight,
        value: 70,
        unit: 'kg',
        measuredAt: DateTime(2025, 1, 10, 8),
      );
      final latest = await health.watchLatest(HealthMetricType.weight).first;
      expect(latest!.value, 70);
      expect(await health.watchLatest(HealthMetricType.bodyFat).first, isNull);
    });
  });

  group('workouts', () {
    late DriftWorkoutRepository workouts;
    setUp(() => workouts = DriftWorkoutRepository(db));

    test('add, edit and delete', () async {
      final id = await workouts.addWorkout(
        type: WorkoutType.other,
        customLabel: ' Climbing ',
        durationMinutes: 60,
        startedAt: DateTime(2025, 1, 15, 18),
        notes: '  felt good ',
      );
      var list = await workouts.watchRange(from: from, to: to).first;
      expect(list.single.displayName, 'Climbing');
      expect(list.single.notes, 'felt good');
      expect(list.single.isManual, isTrue);

      await workouts.updateWorkout(
        id,
        type: WorkoutType.run,
        customLabel: 'ignored',
        durationMinutes: 30,
        startedAt: DateTime(2025, 1, 15, 18),
        notes: '',
      );
      list = await workouts.watchRange(from: from, to: to).first;
      expect(list.single.type, WorkoutType.run);
      expect(list.single.customLabel, isNull);
      expect(list.single.notes, isNull);
      expect(list.single.durationMinutes, 30);

      await workouts.deleteWorkout(id);
      expect(await workouts.watchRange(from: from, to: to).first, isEmpty);
    });

    test('lists newest first and respects the range', () async {
      for (final d in [10, 20, 15]) {
        await workouts.addWorkout(
          type: WorkoutType.walk,
          durationMinutes: d,
          startedAt: DateTime(2025, 1, d, 7),
        );
      }
      await workouts.addWorkout(
        type: WorkoutType.walk,
        durationMinutes: 99,
        startedAt: DateTime(2024, 12, 31, 7),
      );
      final list = await workouts.watchRange(from: from, to: to).first;
      expect(list.map((w) => w.durationMinutes), [20, 15, 10]);
    });
  });

  group('height setting', () {
    test('is stored, replaced and cleared', () async {
      final settings = DriftSettingsRepository(db);
      expect(await settings.watchHeightCm().first, isNull);
      await settings.setHeightCm(175.5);
      expect(await settings.watchHeightCm().first, 175.5);
      await settings.setHeightCm(180);
      expect(await settings.watchHeightCm().first, 180);
      await settings.setHeightCm(null);
      expect(await settings.watchHeightCm().first, isNull);
    });
  });

  group('migration', () {
    test('schema 1 data survives the upgrade to schema 2', () async {
      final upgraded = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            legacyHabitTablesSql.forEach(raw.execute);
            // A schema 1 health_metrics table with one existing record.
            raw.execute('''
              CREATE TABLE health_metrics (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                type TEXT NOT NULL,
                value REAL NOT NULL,
                unit TEXT NOT NULL,
                measured_at INTEGER NOT NULL,
                source TEXT NOT NULL DEFAULT 'manual',
                created_at INTEGER NOT NULL DEFAULT (strftime('%s','now'))
              )
            ''');
            raw.execute(
              "INSERT INTO health_metrics (type, value, unit, measured_at) "
              "VALUES ('weight', 71.5, 'kg', 1736899200)",
            );
            // Schema 1 also had meals, which the schema 3 step rebuilds.
            raw.execute(
              'CREATE TABLE meals ('
              'id INTEGER PRIMARY KEY AUTOINCREMENT, '
              'name TEXT NOT NULL, '
              "meal_type TEXT NOT NULL DEFAULT 'other', "
              'logged_at INTEGER NOT NULL, '
              'calories REAL NOT NULL DEFAULT 0, '
              'protein_g REAL NOT NULL DEFAULT 0, '
              'carbs_g REAL NOT NULL DEFAULT 0, '
              'fat_g REAL NOT NULL DEFAULT 0, '
              'fibre_g REAL NOT NULL DEFAULT 0, '
              "created_at INTEGER NOT NULL DEFAULT (strftime('%s','now')))",
            );
            raw.execute('PRAGMA user_version = 1');
          },
        ),
      );
      addTearDown(upgraded.close);

      final repo = DriftHealthRepository(upgraded);
      final latest = await repo.watchLatest(HealthMetricType.weight).first;
      expect(latest!.value, 71.5);
      expect(latest.externalId, isNull);
      expect(latest.source, MetricSource.manual);

      // New structures work after the upgrade.
      final workouts = DriftWorkoutRepository(upgraded);
      await workouts.addWorkout(
        type: WorkoutType.yoga,
        durationMinutes: 20,
        startedAt: DateTime(2025, 1, 15, 7),
      );
      expect(
        await workouts
            .watchRange(from: DateTime(2025, 1, 1), to: DateTime(2025, 1, 31))
            .first,
        hasLength(1),
      );
      await repo.addMetric(
        type: HealthMetricType.steps,
        value: 100,
        unit: 'steps',
        measuredAt: DateTime(2025, 1, 15, 7),
        source: MetricSource.healthConnect,
        externalId: 'abc',
      );
    });
  });
}
