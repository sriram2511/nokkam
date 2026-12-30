import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../domain/models/personal_data.dart';
import '../../domain/repositories/repositories.dart';
import '../database/app_database.dart';

/// Export, counts, clearing and database facts, on top of [AppDatabase].
///
/// Clearing runs in one transaction and deletes children before parents, so
/// no foreign key is left pointing at a missing row. Each scope lists only its
/// own tables. Nothing is ever deleted as a side effect of another scope.
class DriftPersonalDataRepository implements PersonalDataRepository {
  DriftPersonalDataRepository(this._db, {Future<File> Function()? dbFile})
    : _dbFile = dbFile ?? databaseFile;

  final AppDatabase _db;
  final Future<File> Function() _dbFile;

  /// Written as ISO-8601 strings so the export reads without the app.
  static const _serializer = ValueSerializer.defaults(
    serializeDateTimeValuesAsString: true,
  );

  static const formatName = 'nokkam-export';
  static const formatVersion = 1;

  // -- Counts ----------------------------------------------------------------

  @override
  Future<List<DataCount>> countsFor(DataScope scope) async {
    final out = <DataCount>[];
    for (final (label, count) in _countsOf(scope)) {
      out.add(DataCount(label, await count()));
    }
    return out;
  }

  Future<int> _rows(String table, [String? where]) async {
    final sql =
        'SELECT COUNT(*) AS c FROM "$table"${where == null ? '' : ' WHERE $where'}';
    final row = await _db.customSelect(sql).getSingle();
    return row.read<int>('c');
  }

  /// Each row count with the label shown before a clear.
  List<(String, Future<int> Function())> _countsOf(DataScope scope) {
    Future<int> t(String name) => _rows(name);
    final usageSettings = "setting_key LIKE 'usage.%'";
    return switch (scope) {
      DataScope.health => [
        ('Health records', () => t(_db.healthMetrics.actualTableName)),
        ('Workouts', () => t(_db.workouts.actualTableName)),
      ],
      DataScope.nutrition => [
        ('Meals', () => t(_db.meals.actualTableName)),
        ('Custom and saved foods', () => t(_db.foods.actualTableName)),
        ('Food datasets', () => t(_db.foodDatasets.actualTableName)),
        (
          'Calorie and macro targets',
          () => t(_db.nutritionTargets.actualTableName),
        ),
      ],
      DataScope.learning => [
        ('Books in your library', () => t(_db.personalBooks.actualTableName)),
        ('Reading sessions', () => t(_db.readingSessions.actualTableName)),
        ('Reading goals', () => t(_db.readingGoalRecords.actualTableName)),
      ],
      DataScope.discipline => [
        ('Habits', () => t(_db.habits.actualTableName)),
        ('Habit completions', () => t(_db.habitCompletions.actualTableName)),
        ('Priorities', () => t(_db.priorities.actualTableName)),
        ('Routines', () => t(_db.routines.actualTableName)),
        ('Routine steps', () => t(_db.routineSteps.actualTableName)),
        (
          'Routine step completions',
          () => t(_db.routineStepCompletions.actualTableName),
        ),
        ('Personal goals', () => t(_db.personalGoals.actualTableName)),
        ('Goal milestones', () => t(_db.goalMilestones.actualTableName)),
      ],
      DataScope.digitalWellbeing => [
        ('Daily screen-time history', () => t(_db.usageDaily.actualTableName)),
        ('Screen-time targets', () => t(_db.usageGoals.actualTableName)),
        (
          'Alert settings',
          () => _rows(_db.appSettings.actualTableName, usageSettings),
        ),
      ],
      DataScope.aiAssistant => [
        ('Conversations', () => t(_db.aiConversations.actualTableName)),
        ('Messages', () => t(_db.aiMessages.actualTableName)),
      ],
      DataScope.everything => [
        for (final m in DataScope.values)
          if (m.isModule) ..._countsOf(m),
        ('Book search cache', () => t(_db.bookSearchCache.actualTableName)),
        ('Book metadata cache', () => t(_db.bookMetadataCache.actualTableName)),
        ('Settings', () => t(_db.appSettings.actualTableName)),
      ],
    };
  }

  // -- Clearing --------------------------------------------------------------

  @override
  Future<void> clear(DataScope scope) => _db.transaction(() async {
    for (final step in _clearSteps(scope)) {
      await step();
    }
  });

  /// Children first. The order matters: see the comments on each module.
  List<Future<void> Function()> _clearSteps(DataScope scope) => switch (scope) {
    DataScope.health => [
      () => _db.delete(_db.healthMetrics).go(),
      () => _db.delete(_db.workouts).go(),
      () => _db.delete(_db.sleepSessions).go(),
    ],
    // Meals point at foods with SET NULL, and food servings and foods are
    // removed by cascade. Deleting meals first keeps the order explicit.
    DataScope.nutrition => [
      () => _db.delete(_db.meals).go(),
      () => _db.delete(_db.foodServings).go(),
      () => _db.delete(_db.foods).go(),
      () => _db.delete(_db.foodDatasets).go(),
      () => _db.delete(_db.nutritionTargets).go(),
    ],
    DataScope.learning => [
      () => _db.delete(_db.readingSessions).go(),
      () => _db.delete(_db.readingGoalRecords).go(),
      () => _db.delete(_db.personalBooks).go(),
    ],
    DataScope.discipline => [
      () => _db.delete(_db.habitCompletions).go(),
      () => _db.delete(_db.habits).go(),
      () => _db.delete(_db.priorities).go(),
      () => _db.delete(_db.routineStepCompletions).go(),
      () => _db.delete(_db.routineSteps).go(),
      () => _db.delete(_db.routines).go(),
      () => _db.delete(_db.goalMilestones).go(),
      () => _db.delete(_db.personalGoals).go(),
    ],
    DataScope.digitalWellbeing => [
      () => _db.delete(_db.usageDaily).go(),
      () => _db.delete(_db.usageGoals).go(),
      () => (_db.delete(
        _db.appSettings,
      )..where((s) => s.settingKey.like('usage.%'))).go(),
    ],
    DataScope.aiAssistant => [
      () => _db.delete(_db.aiMessages).go(),
      () => _db.delete(_db.aiConversations).go(),
    ],
    DataScope.everything => [
      for (final m in DataScope.values)
        if (m.isModule) ..._clearSteps(m),
      () => _db.delete(_db.bookSearchCache).go(),
      () => _db.delete(_db.bookMetadataCache).go(),
      () => _db.delete(_db.appSettings).go(),
    ],
  };

  // -- Export ----------------------------------------------------------------

  @override
  Future<String> exportJson({required String appVersion}) async {
    final settings = await (_db.select(
      _db.appSettings,
    )..where((s) => s.settingKey.isNotIn(secretSettingKeys.toList()))).get();

    final doc = <String, Object?>{
      'format': formatName,
      'formatVersion': formatVersion,
      'app': {'name': 'NOKKAM', 'version': appVersion},
      'schemaVersion': _db.schemaVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'includes': [
        for (final m in DataScope.values)
          if (m.isModule) m.label,
        'Settings, except credentials',
      ],
      'excludes': [
        'Google Books API key (a credential)',
        'Book search and metadata caches (temporary, downloaded again)',
      ],
      'data': {
        'habits': await _dump(_db.habits),
        'habitCompletions': await _dump(_db.habitCompletions),
        'priorities': await _dump(_db.priorities),
        'healthMetrics': await _dump(_db.healthMetrics),
        'workouts': await _dump(_db.workouts),
        'foodDatasets': await _dump(_db.foodDatasets),
        'foods': await _dump(_db.foods),
        'foodServings': await _dump(_db.foodServings),
        'meals': await _dump(_db.meals),
        'nutritionTargets': await _dump(_db.nutritionTargets),
        'personalBooks': await _dump(_db.personalBooks),
        'readingSessions': await _dump(_db.readingSessions),
        'readingGoalRecords': await _dump(_db.readingGoalRecords),
        'routines': await _dump(_db.routines),
        'routineSteps': await _dump(_db.routineSteps),
        'routineStepCompletions': await _dump(_db.routineStepCompletions),
        'personalGoals': await _dump(_db.personalGoals),
        'goalMilestones': await _dump(_db.goalMilestones),
        'usageDaily': await _dump(_db.usageDaily),
        'usageGoals': await _dump(_db.usageGoals),
        'aiConversations': await _dump(_db.aiConversations),
        'aiMessages': await _dump(_db.aiMessages),
      },
      'settings': [for (final s in settings) s.toJson(serializer: _serializer)],
    };
    return const JsonEncoder.withIndent('  ').convert(doc);
  }

  Future<List<Map<String, dynamic>>>
  _dump<T extends Table, D extends DataClass>(TableInfo<T, D> table) async {
    final rows = await _db.select(table).get();
    return [for (final r in rows) r.toJson(serializer: _serializer)];
  }

  // -- Database --------------------------------------------------------------

  @override
  Future<DatabaseInfo> databaseInfo() async {
    String name = 'nokkam.sqlite';
    int? bytes;
    try {
      final file = await _dbFile();
      name = p.basename(file.path);
      bytes = await file.length();
    } on Object {
      // Shown as unavailable on the Data page.
    }
    return DatabaseInfo(
      fileName: name,
      bytes: bytes,
      schemaVersion: _db.schemaVersion,
    );
  }
}
