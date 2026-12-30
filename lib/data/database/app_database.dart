import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

part 'app_database.g.dart';

/// Local-calendar-day columns (`date`) hold keys like `2025-01-31` produced by
/// `dayKey()`. Instants (`measuredAt`, `loggedAt`, ...) are stored as UTC
/// seconds by Drift and read back in local time.

@DataClassName('HabitRow')
class Habits extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 80)();
  TextColumn get description => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  /// Non-null means archived: hidden from today's list, history preserved.
  DateTimeColumn get archivedAt => dateTime().nullable()();

  // Added in schema 5 (Discipline module).

  /// `HabitCategory.name`.
  TextColumn get category => text().withDefault(const Constant('other'))();

  /// Scheduled weekdays. Monday is bit 0. 127 is every day.
  IntColumn get weekdayMask => integer().withDefault(const Constant(127))();

  /// First counted day, as a `dayKey`. Existing rows are backfilled from
  /// `createdAt` by the migration.
  TextColumn get startDate => text().nullable()();

  /// False while paused. Separate from `archivedAt`.
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}

@DataClassName('HabitCompletionRow')
@TableIndex(name: 'habit_completions_date', columns: {#date})
class HabitCompletions extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get habitId =>
      integer().references(Habits, #id, onDelete: KeyAction.cascade)();
  TextColumn get date => text().withLength(min: 10, max: 10)();
  DateTimeColumn get completedAt =>
      dateTime().withDefault(currentDateAndTime)();

  @override
  List<Set<Column>> get uniqueKeys => [
    {habitId, date},
  ];
}

@DataClassName('PriorityRow')
@TableIndex(name: 'priorities_date', columns: {#date})
class Priorities extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text().withLength(min: 1, max: 120)();
  TextColumn get category => text().withDefault(const Constant('other'))();
  TextColumn get date => text().withLength(min: 10, max: 10)();
  BoolColumn get isCompleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get completedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  // Added in schema 5 (Discipline module).
  TextColumn get description => text().nullable()();

  /// `PriorityLevel.name`.
  TextColumn get level => text().withDefault(const Constant('medium'))();

  /// Optional deadline, as a `dayKey`.
  TextColumn get dueDate => text().nullable()();
}

@DataClassName('HealthMetricRow')
@TableIndex(name: 'health_metrics_type_measured', columns: {#type, #measuredAt})
class HealthMetrics extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// `HealthMetricType.name`.
  TextColumn get type => text()();
  RealColumn get value => real()();
  TextColumn get unit => text()();
  DateTimeColumn get measuredAt => dateTime()();

  /// `MetricSource.name`.
  TextColumn get source => text().withDefault(const Constant('manual'))();

  /// Id of the record in the originating system (added in schema 2).
  TextColumn get externalId => text().nullable()();

  /// Package name of the app that wrote an imported record (added in
  /// schema 9). Null for manual entries and older imports.
  TextColumn get originApp => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

@DataClassName('WorkoutRow')
@TableIndex(name: 'workouts_started_at', columns: {#startedAt})
class Workouts extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// WorkoutType.name.
  TextColumn get type => text()();
  TextColumn get customLabel => text().nullable()();
  IntColumn get durationMinutes => integer()();
  DateTimeColumn get startedAt => dateTime()();
  TextColumn get notes => text().nullable()();

  /// MetricSource.name.
  TextColumn get source => text().withDefault(const Constant('manual'))();
  TextColumn get externalId => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  /// Package name of the app that wrote an imported workout (added in
  /// schema 9). Null for manual workouts and older imports.
  TextColumn get originApp => text().nullable()();
}

/// A sleep session read from Health Connect (added in schema 9). Each session
/// is kept with its times, origin app and stages. Daily sleep totals are
/// derived from these rows by SleepDayResolver.
@DataClassName('SleepSessionRow')
@TableIndex(name: 'sleep_sessions_wake_date', columns: {#wakeDate})
class SleepSessions extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// MetricSource.name. Only `healthConnect` rows are written today.
  TextColumn get source =>
      text().withDefault(const Constant('healthConnect'))();

  /// Health Connect record id. Unique per source.
  TextColumn get externalId => text()();

  /// Package name of the app that wrote the session.
  TextColumn get originApp => text().nullable()();
  DateTimeColumn get startAt => dateTime()();
  DateTimeColumn get endAt => dateTime()();

  /// Local calendar day the session ended, `yyyy-MM-dd`.
  TextColumn get wakeDate => text().withLength(min: 10, max: 10)();

  /// Time asleep in minutes. Session length when no stages were given.
  RealColumn get asleepMinutes => real()();

  /// JSON object of stage name to minutes, such as `{"deep":70.0}`. Null when
  /// the provider sent no stages.
  TextColumn get stages => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  List<Set<Column>> get uniqueKeys => [
    {source, externalId},
  ];
}

/// An imported set of foods, kept so every food can be traced to its source.
@DataClassName('FoodDatasetRow')
class FoodDatasets extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 80)();
  TextColumn get version => text().nullable()();
  TextColumn get publisher => text().nullable()();
  TextColumn get licence => text().nullable()();
  TextColumn get url => text().nullable()();
  DateTimeColumn get importedAt => dateTime().withDefault(currentDateAndTime)();
}

/// Foods with nutrients per 100 g or 100 ml. A null nutrient is unknown, not
/// zero. [datasetId] is null for foods the user created.
@DataClassName('FoodRow')
class Foods extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 120)();
  TextColumn get localName => text().nullable()();
  TextColumn get category => text().nullable()();

  /// `g` or `ml`.
  TextColumn get basis => text().withDefault(const Constant('g'))();
  RealColumn get caloriesPer100 => real().nullable()();
  RealColumn get proteinPer100 => real().nullable()();
  RealColumn get carbsPer100 => real().nullable()();
  RealColumn get fatPer100 => real().nullable()();
  RealColumn get fibrePer100 => real().nullable()();
  IntColumn get datasetId => integer().nullable().references(
    FoodDatasets,
    #id,
    onDelete: KeyAction.cascade,
  )();

  /// The food's code inside its dataset.
  TextColumn get sourceRef => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  // Added in schema 8 (Food dataset).

  /// `FoodDiet.storedValue` from the dataset. Null for custom foods and for
  /// rows imported before schema 8.
  TextColumn get dietType => text().nullable()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {datasetId, sourceRef},
  ];
}

@DataClassName('FoodServingRow')
class FoodServings extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get foodId =>
      integer().references(Foods, #id, onDelete: KeyAction.cascade)();

  /// Names one unit, such as "idli". Quantity multiplies it.
  TextColumn get label => text().withLength(min: 1, max: 40)();

  /// Grams or millilitres in one serving, per the food's basis.
  RealColumn get baseAmount => real()();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();

  /// `ServingOrigin.name`.
  TextColumn get origin => text().withDefault(const Constant('user'))();

  @override
  List<Set<Column>> get uniqueKeys => [
    {foodId, label},
  ];
}

/// A logged food entry. Nutrient columns are a snapshot taken when the entry
/// was saved, so editing or deleting a food never changes past meals. A null
/// nutrient is unknown, not zero (nullable since schema 3).
@DataClassName('MealRow')
@TableIndex(name: 'meals_logged_at', columns: {#loggedAt})
class Meals extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 120)();
  TextColumn get mealType => text().withDefault(const Constant('other'))();
  DateTimeColumn get loggedAt => dateTime()();
  RealColumn get calories => real().nullable()();
  RealColumn get proteinG => real().nullable()();
  RealColumn get carbsG => real().nullable()();
  RealColumn get fatG => real().nullable()();
  RealColumn get fibreG => real().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  // Added in schema 3.
  IntColumn get foodId => integer().nullable().references(
    Foods,
    #id,
    onDelete: KeyAction.setNull,
  )();
  RealColumn get quantity => real().nullable()();
  TextColumn get servingLabel => text().nullable()();
  RealColumn get servingBaseAmount => real().nullable()();

  /// `EntryOrigin.name`.
  TextColumn get origin => text().withDefault(const Constant('manual'))();
  TextColumn get sourceName => text().nullable()();
  TextColumn get sourceRef => text().nullable()();
}

/// Target history. The row with the latest `effectiveFrom` is the active one.
@DataClassName('NutritionTargetRow')
class NutritionTargets extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get effectiveFrom => text().withLength(min: 10, max: 10)();
  RealColumn get calories => real().nullable()();
  RealColumn get proteinG => real().nullable()();
  RealColumn get carbsG => real().nullable()();
  RealColumn get fatG => real().nullable()();
  RealColumn get fibreG => real().nullable()();
}

/// The user's library. Personal data only. Catalogue fields were copied here
/// when the book was added and are not refreshed from the cache.
@DataClassName('PersonalBookRow')
@TableIndex(name: 'personal_books_status', columns: {#status})
@TableIndex(name: 'personal_books_title', columns: {#title})
class PersonalBooks extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text().withLength(min: 1, max: 200)();
  TextColumn get author => text().nullable()();
  IntColumn get totalPages => integer().nullable()();
  IntColumn get currentPage => integer().withDefault(const Constant(0))();

  /// Local-day keys like `2025-01-31`.
  TextColumn get startDate => text().nullable()();
  TextColumn get completedDate => text().nullable()();

  /// `BookStatus.name`.
  TextColumn get status => text().withDefault(const Constant('notStarted'))();
  TextColumn get coverUrl => text().nullable()();
  TextColumn get description => text().nullable()();
  TextColumn get publisher => text().nullable()();
  TextColumn get publishedDate => text().nullable()();
  TextColumn get isbn10 => text().nullable()();
  TextColumn get isbn13 => text().nullable()();
  TextColumn get notes => text().nullable()();
  IntColumn get rating => integer().nullable()();
  BoolColumn get isFavourite => boolean().withDefault(const Constant(false))();

  /// Google Books volume ID. Unique, so a volume is added once.
  TextColumn get volumeId => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  List<Set<Column>> get uniqueKeys => [
    {volumeId},
  ];
}

/// Reading history. [bookId] becomes null if the book is deleted; the title
/// logged at the time is kept so totals and history stay intact.
@DataClassName('ReadingSessionRow')
@TableIndex(name: 'reading_sessions_date', columns: {#date})
@TableIndex(name: 'reading_sessions_book_date', columns: {#bookId, #date})
class ReadingSessions extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get bookId => integer().nullable().references(
    PersonalBooks,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get bookTitle => text().withLength(min: 1, max: 200)();

  /// Local-day key.
  TextColumn get date => text().withLength(min: 10, max: 10)();
  IntColumn get startPage => integer()();
  IntColumn get endPage => integer()();
  IntColumn get durationMinutes => integer().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

@DataClassName('RoutineRow')
class Routines extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 80)();

  /// `RoutineKind.name`.
  TextColumn get kind => text().withDefault(const Constant('custom'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  /// Non-null means removed from lists. Completion history is kept.
  DateTimeColumn get archivedAt => dateTime().nullable()();
}

@DataClassName('RoutineStepRow')
@TableIndex(name: 'routine_steps_routine', columns: {#routineId, #sortOrder})
class RoutineSteps extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get routineId =>
      integer().references(Routines, #id, onDelete: KeyAction.cascade)();
  TextColumn get title => text().withLength(min: 1, max: 80)();
  IntColumn get sortOrder => integer()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  /// Non-null means removed from the routine. Completion history is kept.
  DateTimeColumn get archivedAt => dateTime().nullable()();
}

@DataClassName('RoutineCompletionRow')
@TableIndex(name: 'routine_completions_date', columns: {#date})
class RoutineStepCompletions extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get stepId =>
      integer().references(RoutineSteps, #id, onDelete: KeyAction.cascade)();
  TextColumn get date => text().withLength(min: 10, max: 10)();
  DateTimeColumn get completedAt =>
      dateTime().withDefault(currentDateAndTime)();

  @override
  List<Set<Column>> get uniqueKeys => [
    {stepId, date},
  ];
}

@DataClassName('PersonalGoalRow')
class PersonalGoals extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text().withLength(min: 1, max: 120)();
  TextColumn get description => text().nullable()();

  /// Optional target, as a `dayKey`.
  TextColumn get targetDate => text().nullable()();

  /// 0..100. Used only while the goal has no milestones.
  IntColumn get manualProgress => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get archivedAt => dateTime().nullable()();
}

@DataClassName('GoalMilestoneRow')
@TableIndex(name: 'goal_milestones_goal', columns: {#goalId})
class GoalMilestones extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get goalId =>
      integer().references(PersonalGoals, #id, onDelete: KeyAction.cascade)();
  TextColumn get title => text().withLength(min: 1, max: 120)();
  BoolColumn get isCompleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get completedAt => dateTime().nullable()();
  IntColumn get sortOrder => integer()();
}

/// One row. A null column means no goal.
@DataClassName('ReadingGoalRow')
class ReadingGoalRecords extends Table {
  @override
  String get tableName => 'reading_goals';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get dailyPages => integer().nullable()();
  IntColumn get weeklyPages => integer().nullable()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}

/// Catalogue data seen in searches, kept for offline use. Never read as a
/// personal record.
@DataClassName('BookMetadataRow')
class BookMetadataCache extends Table {
  TextColumn get volumeId => text()();
  TextColumn get title => text()();
  TextColumn get subtitle => text().nullable()();

  /// JSON array of strings.
  TextColumn get authors => text().withDefault(const Constant('[]'))();
  TextColumn get description => text().nullable()();
  TextColumn get publisher => text().nullable()();
  TextColumn get publishedDate => text().nullable()();
  IntColumn get pageCount => integer().nullable()();
  TextColumn get isbn10 => text().nullable()();
  TextColumn get isbn13 => text().nullable()();

  /// JSON array of strings.
  TextColumn get categories => text().withDefault(const Constant('[]'))();
  TextColumn get language => text().nullable()();
  TextColumn get coverUrl => text().nullable()();
  TextColumn get previewLink => text().nullable()();
  TextColumn get infoLink => text().nullable()();
  DateTimeColumn get fetchedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {volumeId};
}

/// One cached search page: which volumes came back for a query and offset.
@DataClassName('BookSearchRow')
class BookSearchCache extends Table {
  /// Built query and start index, for example `intitle:"dune"|0`.
  TextColumn get cacheKey => text()();
  IntColumn get totalItems => integer()();

  /// JSON array of volume IDs, in result order.
  TextColumn get volumeIds => text()();
  DateTimeColumn get fetchedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {cacheKey};
}

/// One app's foreground usage on one local day, stored as a snapshot. Rows are
/// written when the app reads usage from Android, never fabricated.
@DataClassName('UsageDailyRow')
class UsageDaily extends Table {
  /// Local calendar day, `yyyy-MM-dd`.
  TextColumn get day => text()();
  TextColumn get packageName => text()();
  TextColumn get appLabel => text()();
  IntColumn get foregroundMs => integer()();

  /// Approximate app opens, derived from foreground events.
  IntColumn get opens => integer().withDefault(const Constant(0))();

  /// `live` (taken during that day) or `android` (read after it ended).
  TextColumn get source => text().withDefault(const Constant('live'))();

  @override
  Set<Column> get primaryKey => {day, packageName};
}

/// A screen-time target. [goalKey] is the package name, or `__total__` for
/// the daily total.
@DataClassName('UsageGoalRow')
class UsageGoals extends Table {
  TextColumn get goalKey => text()();
  TextColumn get packageName => text().nullable()();
  TextColumn get appLabel => text().nullable()();
  IntColumn get targetMinutes => integer()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {goalKey};
}

/// An AI Assistant conversation. Stored on this device only.
@DataClassName('AiConversationRow')
class AiConversations extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
}

/// One message in a conversation. Deleted with its conversation.
@DataClassName('AiMessageRow')
@TableIndex(
  name: 'ai_messages_conversation',
  columns: {#conversationId, #createdAt},
)
class AiMessages extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get conversationId =>
      integer().references(AiConversations, #id, onDelete: KeyAction.cascade)();

  /// user or ssistant.
  TextColumn get role => text()();

  /// The question, or the reply summary.
  TextColumn get body => text()();
  DateTimeColumn get createdAt => dateTime()();

  /// Which provider answered, for assistant messages.
  TextColumn get providerId => text().nullable()();

  /// JSON: reply fields, data notes and the period used. Assistant messages.
  TextColumn get details => text().nullable()();

  /// JSON: the exact request payload. Question messages.
  TextColumn get payload => text().nullable()();
}

@DataClassName('AppSettingRow')
class AppSettings extends Table {
  TextColumn get settingKey => text()();
  TextColumn get settingValue => text()();

  @override
  Set<Column> get primaryKey => {settingKey};
}

@DriftDatabase(
  tables: [
    Habits,
    HabitCompletions,
    Priorities,
    HealthMetrics,
    Workouts,
    SleepSessions,
    FoodDatasets,
    Foods,
    FoodServings,
    Meals,
    NutritionTargets,
    PersonalBooks,
    ReadingSessions,
    ReadingGoalRecords,
    BookMetadataCache,
    BookSearchCache,
    Routines,
    RoutineSteps,
    RoutineStepCompletions,
    PersonalGoals,
    GoalMilestones,
    UsageDaily,
    UsageGoals,
    AppSettings,
    AiConversations,
    AiMessages,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  /// Opens the on-device database file.
  factory AppDatabase.open() => AppDatabase(_openConnection());

  /// Bump this and add a step to [migration] whenever a table changes.
  /// Then regenerate code with `dart run build_runner build` (see README).
  @override
  int get schemaVersion => databaseSchemaVersion;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      // Schema 2 (Health module): workouts table, health_metrics.external_id.
      if (from < 2) {
        await m.createTable(workouts);
        await m.createIndex(workoutsStartedAt);
        await m.addColumn(healthMetrics, healthMetrics.externalId);
      }
      // Schema 3 (Nutrition module): food tables, and meals gets food links,
      // serving details, provenance, and nullable nutrient columns. SQLite
      // cannot relax NOT NULL in place, so meals is rebuilt by Drift, which
      // copies every existing row and its values unchanged.
      if (from < 3) {
        await m.createTable(foodDatasets);
        await m.createTable(foods);
        await m.createTable(foodServings);
        await m.alterTable(
          TableMigration(
            meals,
            newColumns: [
              meals.foodId,
              meals.quantity,
              meals.servingLabel,
              meals.servingBaseAmount,
              meals.origin,
              meals.sourceName,
              meals.sourceRef,
            ],
          ),
        );
      }
      // Schema 4 (Learning module): purely additive. Five new tables and
      // their indexes. No existing table is touched.
      if (from < 4) {
        await m.createTable(personalBooks);
        await m.createTable(readingSessions);
        await m.createTable(readingGoalRecords);
        await m.createTable(bookMetadataCache);
        await m.createTable(bookSearchCache);
        await m.createIndex(personalBooksStatus);
        await m.createIndex(personalBooksTitle);
        await m.createIndex(readingSessionsDate);
        await m.createIndex(readingSessionsBookDate);
      }
      // Schema 5 (Discipline module): additive. New columns on habits and
      // priorities, all nullable or defaulted, plus five new tables. Existing
      // rows keep every value. Habits become daily (weekday_mask = 127) and
      // start_date is backfilled from created_at in local time.
      if (from < 5) {
        await m.addColumn(habits, habits.category);
        await m.addColumn(habits, habits.weekdayMask);
        await m.addColumn(habits, habits.startDate);
        await m.addColumn(habits, habits.isActive);
        await m.addColumn(priorities, priorities.description);
        await m.addColumn(priorities, priorities.level);
        await m.addColumn(priorities, priorities.dueDate);
        await m.createTable(routines);
        await m.createTable(routineSteps);
        await m.createTable(routineStepCompletions);
        await m.createTable(personalGoals);
        await m.createTable(goalMilestones);
        await m.createIndex(routineStepsRoutine);
        await m.createIndex(routineCompletionsDate);
        await m.createIndex(goalMilestonesGoal);
        await backfillHabitStartDates();
      }
      // Schema 6 (Digital Wellbeing): purely additive. Two new tables. Alert
      // settings use new keys in the existing app_settings table. Nothing
      // existing is touched.
      if (from < 6) {
        await m.createTable(usageDaily);
        await m.createTable(usageGoals);
      }
      // Schema 7 (AI Assistant): purely additive. Two new tables and one
      // index. AI settings use new keys in the existing app_settings table.
      // Nothing existing is touched.
      if (from < 7) {
        await m.createTable(aiConversations);
        await m.createTable(aiMessages);
        await m.createIndex(aiMessagesConversation);
      }
      // Schema 8 (Food dataset): purely additive. One nullable column on
      // foods for the diet filter. Existing rows keep NULL. Databases older
      // than schema 3 create foods above, already with this column, so only
      // databases that had foods before this step need it added.
      if (from >= 3 && from < 8) {
        await m.addColumn(foods, foods.dietType);
      }
      // Schema 9 (Sleep sessions): additive. One new table with its index,
      // and an origin_app column on health_metrics and workouts. Existing
      // rows keep every value. Legacy imported daily sleep totals (externalId
      // `day:sleep:...`) stay as they are. A day gets a session-based total
      // only once Health Connect sessions are read for it, and that total
      // then replaces the legacy row for the same day.
      // The workouts table is created by the schema 2 step with its current
      // columns, so it already has origin_app when from < 2.
      if (from < 9) {
        await m.createTable(sleepSessions);
        await m.createIndex(sleepSessionsWakeDate);
        await m.addColumn(healthMetrics, healthMetrics.originApp);
        if (from >= 2) {
          await m.addColumn(workouts, workouts.originApp);
        }
      }
      // Add `if (from < 10) { ... }` steps here.
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  /// Sets `start_date` from `created_at` (local calendar day) for habits that
  /// have none. Never overwrites a value.
  Future<void> backfillHabitStartDates() async {
    final rows = await (select(
      habits,
    )..where((h) => h.startDate.isNull())).get();
    for (final h in rows) {
      final c = h.createdAt;
      final key =
          '${c.year.toString().padLeft(4, '0')}-'
          '${c.month.toString().padLeft(2, '0')}-'
          '${c.day.toString().padLeft(2, '0')}';
      await (update(habits)..where((t) => t.id.equals(h.id))).write(
        HabitsCompanion(startDate: Value(key)),
      );
    }
  }
}

/// The schema version this build expects. Kept at top level so the backup
/// step below can compare against it without an instance.
const databaseSchemaVersion = 9;

QueryExecutor _openConnection() {
  return LazyDatabase(() async {
    final file = await databaseFile();
    return NativeDatabase.createInBackground(
      file,
      // Runs before any migration. If the file is older than this build,
      // copy it first so a failed upgrade can be undone by hand.
      setup: (db) {
        final version = db.select('PRAGMA user_version').first['user_version'];
        if (version is int && version > 0 && version < databaseSchemaVersion) {
          final backup = p.join(
            file.parent.path,
            'nokkam.sqlite.v$version.bak',
          );
          file.copySync(backup);
        }
      },
    );
  });
}

/// The on-device database file, in the app documents folder.
Future<File> databaseFile() async {
  final dir = await getApplicationDocumentsDirectory();
  return File(p.join(dir.path, 'nokkam.sqlite'));
}
