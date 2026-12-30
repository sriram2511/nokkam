import '../models/ai.dart';
import '../models/personal_data.dart';
import '../models/user_preferences.dart';
import '../models/app_theme_mode.dart';
import '../models/book.dart';
import '../models/food.dart';
import '../models/habit.dart';
import '../models/health_integration.dart';
import '../models/health_metric.dart';
import '../models/insights.dart';
import '../models/insights_range.dart';
import '../models/meal.dart';
import '../models/sleep.dart';
import '../models/nutrition.dart';
import '../models/personal_goal.dart';
import '../models/priority.dart';
import '../models/routine.dart';
import '../models/screen_time.dart';
import '../models/usage_history.dart';
import '../models/workout.dart';

/// Habits and their per-day completion.
abstract interface class HabitRepository {
  /// Habits that are listed (active, not archived) and scheduled on [day],
  /// with completion state. This is the one source for the Dashboard and the
  /// Discipline Today list.
  Stream<List<HabitEntry>> watchEntriesForDay(DateTime day);

  /// Every habit, including paused and archived ones, oldest first.
  Stream<List<Habit>> watchHabits();

  /// Every completed day, per habit id. Includes paused and archived habits.
  Stream<Map<int, Set<DateTime>>> watchCompletions();

  /// [startDate] defaults to today. [weekdayMask] must select at least one day.
  Future<int> addHabit({
    required String name,
    String? description,
    HabitCategory category = HabitCategory.other,
    int weekdayMask = allWeekdays,
    DateTime? startDate,
  });

  /// Omitted [category], [weekdayMask] and [startDate] keep their value.
  Future<void> updateHabit(
    int id, {
    required String name,
    String? description,
    HabitCategory? category,
    int? weekdayMask,
    DateTime? startDate,
  });

  /// Pauses or resumes. History is never touched.
  Future<void> setActive(int id, {required bool active});

  /// Hides the habit but keeps its completion history.
  Future<void> archiveHabit(int id);
  Future<void> unarchiveHabit(int id);
  Future<void> setCompleted(
    int habitId,
    DateTime day, {
    required bool completed,
  });
}

abstract interface class PriorityRepository {
  /// Priorities planned for [day].
  Stream<List<Priority>> watchForDay(DateTime day);

  /// Every priority, newest planned day first.
  Stream<List<Priority>> watchAll();

  Future<int> addPriority({
    required String title,
    required PriorityCategory category,
    required DateTime day,
    String? description,
    PriorityLevel level = PriorityLevel.medium,
    DateTime? dueDate,
  });

  /// [day] is the planned day, so this is also how a priority is moved.
  Future<void> updatePriority(
    int id, {
    required String title,
    required PriorityCategory category,
    required DateTime day,
    String? description,
    PriorityLevel level = PriorityLevel.medium,
    DateTime? dueDate,
  });
  Future<void> setCompleted(int id, {required bool completed});
  Future<void> deletePriority(int id);
}

/// Routines with ordered steps. Steps reset daily because completion is stored
/// per step and day.
abstract interface class RoutineRepository {
  /// Active routines with their active steps and completion for [day].
  Stream<List<RoutineDay>> watchForDay(DateTime day);

  /// Every stored step completion, including those of removed steps.
  Stream<List<RoutineStepCompletion>> watchCompletions();

  Future<int> addRoutine({required String name, required RoutineKind kind});
  Future<void> updateRoutine(
    int id, {
    required String name,
    required RoutineKind kind,
  });

  /// Hides the routine. Its completion history is kept.
  Future<void> archiveRoutine(int id);

  /// Appends a step at the end.
  Future<int> addStep(int routineId, String title);
  Future<void> updateStep(int stepId, String title);

  /// Hides the step. Its completion history is kept.
  Future<void> archiveStep(int stepId);

  /// Persists the order. [orderedStepIds] must be exactly the routine's
  /// active steps.
  Future<void> reorderSteps(int routineId, List<int> orderedStepIds);
  Future<void> setStepCompleted(
    int stepId,
    DateTime day, {
    required bool completed,
  });
}

/// Long-term goals with milestones.
abstract interface class PersonalGoalRepository {
  /// Goals that are not archived, oldest first.
  Stream<List<PersonalGoal>> watchGoals();

  /// [manualProgress] must be 0 to 100.
  Future<int> addGoal({
    required String title,
    String? description,
    DateTime? targetDate,
    int manualProgress = 0,
  });
  Future<void> updateGoal(
    int id, {
    required String title,
    String? description,
    DateTime? targetDate,
  });

  /// Throws [ArgumentError] outside 0 to 100.
  Future<void> setManualProgress(int id, int percent);
  Future<void> archiveGoal(int id);

  Future<int> addMilestone(int goalId, String title);
  Future<void> updateMilestone(int id, String title);
  Future<void> setMilestoneCompleted(int id, {required bool completed});
  Future<void> deleteMilestone(int id);
}

abstract interface class HealthRepository {
  Stream<HealthMetric?> watchLatest(HealthMetricType type);
  Stream<List<HealthMetric>> watchRecent(
    HealthMetricType type, {
    int limit = 5,
  });

  /// Records in [from, to] (inclusive, local time), newest first.
  Stream<List<HealthMetric>> watchRange(
    HealthMetricType type, {
    required DateTime from,
    required DateTime to,
  });

  /// Sleep sessions whose wake day is in [from, to] (inclusive), newest
  /// first. Manual sleep entries are not sessions and are not included.
  Stream<List<SleepSession>> watchSleepSessions({
    required DateTime from,
    required DateTime to,
  });

  Future<int> addMetric({
    required HealthMetricType type,
    required double value,
    required String unit,
    required DateTime measuredAt,
    MetricSource source = MetricSource.manual,
    String? externalId,
  });

  /// For daily-total types: edits the manual entry of [day], or creates it.
  /// Imported entries are never touched. Returns the entry id.
  Future<int> upsertDailyTotal({
    required HealthMetricType type,
    required DateTime day,
    required double value,
    required String unit,
  });
  Future<void> updateMetric(
    int id, {
    required double value,
    required String unit,
    required DateTime measuredAt,
  });
  Future<void> deleteMetric(int id);
}

abstract interface class WorkoutRepository {
  /// Workouts that started within [from, to] (inclusive days), newest first.
  Stream<List<Workout>> watchRange({
    required DateTime from,
    required DateTime to,
  });

  Future<int> addWorkout({
    required WorkoutType type,
    String? customLabel,
    required int durationMinutes,
    required DateTime startedAt,
    String? notes,
  });
  Future<void> updateWorkout(
    int id, {
    required WorkoutType type,
    String? customLabel,
    required int durationMinutes,
    required DateTime startedAt,
    String? notes,
  });
  Future<void> deleteWorkout(int id);
}

/// Source of data from an external provider such as Android Health Connect.
/// Nothing in the app depends on it: manual tracking works without one.
/// Reads only happen when the user asks for a sync.
abstract interface class HealthDataSource {
  /// Device and provider state. Does not ask the user for anything.
  Future<HealthDataAvailability> availability();

  /// The data kinds the user has granted read access to. Empty when none are
  /// granted or the provider is not usable.
  Future<Set<HealthDataKind>> grantedKinds();

  /// Shows the provider's permission sheet for [kinds], or for every
  /// [HealthDataKind] when [kinds] is null. Only the kinds asked for are
  /// requested, so enabling sleep never asks for other data.
  Future<void> requestAccess({Set<HealthDataKind>? kinds});

  /// Revokes NOKKAM's read access in the provider.
  Future<void> revokeAccess();

  /// Opens the provider's install or update prompt, where one exists.
  Future<void> installProvider();

  /// Opens the provider's own settings screen.
  Future<void> openProviderSettings();

  /// Records of [kind] between local days [from] and [to], inclusive. Daily
  /// kinds return one record per day with data. Throws [HealthSyncException]
  /// when the kind is not granted or the provider fails.
  Future<ImportedHealthData> read({
    required HealthDataKind kind,
    required DateTime from,
    required DateTime to,
  });

  /// A token for changes to the record kinds in [kinds] (weight, body fat,
  /// workouts). Null when the provider cannot track changes.
  Future<String?> createChangesToken(Set<HealthDataKind> kinds);

  /// Changes since [token]. Returns one page; check `hasMore`.
  Future<HealthChangeBatch> readChanges(String token);
}

/// Stores imported provider records. Every write matches an existing row by
/// source and externalId first, so repeated syncs never duplicate a record.
/// Rows with source `manual` are never matched, changed or removed here.
abstract interface class HealthImportRepository {
  /// Inserts or updates [data]. Returns the number of rows written.
  Future<int> upsertImported(ImportedHealthData data);

  /// Removes imported rows whose externalId is in [externalIds]. Returns the
  /// number of rows removed.
  Future<int> deleteImported(Iterable<String> externalIds);

  /// After a full read of [kind] over [from, to], removes imported rows of
  /// that kind in the window whose externalId is not in [keep]. Records
  /// deleted in the provider then disappear here too.
  Future<int> reconcileImported({
    required HealthDataKind kind,
    required DateTime from,
    required DateTime to,
    required Set<String> keep,
  });
}

/// Small string store for app state such as sync progress. Backed by the
/// existing app settings table.
abstract interface class KeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

abstract interface class NutritionRepository {
  /// Totals of meals logged on [day] plus the latest calorie target.
  Stream<NutritionDailySummary> watchDailySummary(DateTime day);

  /// Entries logged from the start of [from] to the end of [to], oldest first.
  Stream<List<MealEntry>> watchEntries({
    required DateTime from,
    required DateTime to,
  });

  Future<int> addEntry(MealEntryDraft draft);

  /// Replaces an entry's values. Keeps its id.
  Future<void> updateEntry(int id, MealEntryDraft draft);

  Future<void> deleteEntry(int id);

  /// Targets in effect on [day]: the latest set saved on or before it.
  Stream<NutritionTargetValues> watchTargets(DateTime day);

  /// Saves targets taking effect on [effectiveFrom]. Earlier days keep the
  /// targets they had. A null value clears that target.
  Future<void> saveTargets(
    NutritionTargetValues targets, {
    required DateTime effectiveFrom,
  });
}

/// Foods, servings and imported datasets.
abstract interface class FoodRepository {
  /// Foods matching [query] in name, local name or category. Every word must
  /// match. With no query, [category] or [diet] alone browses matching foods.
  /// Updates when foods change.
  Stream<List<Food>> watchSearch(
    String query, {
    int limit = 50,
    String? category,
    FoodDiet? diet,
  });

  /// Distinct food categories in the database, sorted.
  Stream<List<String>> watchCategories();

  /// The dataset with this exact name, if one is stored.
  Future<FoodDataset?> datasetNamed(String name);

  /// Stores or refreshes the bundled dataset. The dataset row is kept and
  /// updated in place, so its foods are never duplicated. Foods that have a
  /// matching code are updated, new codes are added, and foods the new
  /// version no longer lists are removed. Logged meals keep their values.
  Future<FoodImportOutcome> replaceBundledDataset(
    FoodDatasetInfo info,
    List<FoodDraft> foods,
  );

  /// Foods used in recent meals, most recent first.
  Stream<List<Food>> watchRecent({int limit = 10});

  Future<Food?> getFood(int id);

  Stream<List<Food>> watchCustomFoods();

  Stream<List<FoodDataset>> watchDatasets();

  Future<int> addCustomFood(FoodDraft draft);

  /// Replaces a custom food. Meal entries already logged keep their values.
  Future<void> updateCustomFood(int id, FoodDraft draft);

  /// Deletes a food. Meal entries already logged keep their values.
  Future<void> deleteFood(int id);

  /// Stores [foods] under [info]. Importing the same dataset again updates
  /// foods that have the same code (or name, when there is no code).
  Future<FoodImportOutcome> importDataset(
    FoodDatasetInfo info,
    List<FoodDraft> foods,
  );

  /// Deletes a dataset and its foods. Logged meals keep their values.
  Future<void> deleteDataset(int id);
}

/// Text read from a file the user chose.
class PickedTextFile {
  const PickedTextFile({required this.name, required this.content});

  final String name;
  final String content;
}

/// Lets the user choose a food data file.
abstract interface class FoodFileSource {
  /// Null when the user cancels.
  Future<PickedTextFile?> pickTextFile();
}

abstract interface class ScreenTimeRepository {
  /// Reads today's usage once. Never polls. This is the one path for every
  /// screen-time figure, so the Dashboard and Digital Wellbeing agree. When a
  /// history store is attached it also saves today's snapshot and fills in
  /// recent days Android still holds.
  Future<ScreenTimeState> load();

  /// Opens the system Usage Access settings screen.
  Future<void> openUsageAccessSettings();
}

/// Stored daily usage, screen-time targets and alert settings.
abstract interface class UsageHistoryRepository {
  /// Stored days from [from] to [to], inclusive, oldest first. Days with no
  /// stored rows are absent.
  Stream<List<UsageDay>> watchDays(DateTime from, DateTime to);

  /// How each day in [from, to] was stored, keyed by `dayKey`. Absent days
  /// have never been stored.
  Future<Map<String, UsageSnapshotSource>> snapshotSources(
    DateTime from,
    DateTime to,
  );

  /// Stores [day]. A stored day is only replaced by one with at least as much
  /// usage, so a partial read can never shrink real history. An
  /// [UsageSnapshotSource.android] read replaces a [UsageSnapshotSource.live]
  /// one, and is never replaced by a live one.
  Future<void> saveDay(UsageDay day);

  /// The earliest stored day, or null when nothing is stored yet.
  Stream<DateTime?> watchHistoryStart();

  /// Apps seen in stored history, most recent label per package.
  Stream<List<KnownUsageApp>> watchKnownApps();

  Stream<List<UsageGoal>> watchGoals();
  Future<List<UsageGoal>> getGoals();

  /// Adds or replaces the target for the same app (or the daily total).
  Future<void> saveGoal(UsageGoal goal);
  Future<void> deleteGoal(String key);

  Stream<UsageAlertSettings> watchAlertSettings();
  Future<UsageAlertSettings> getAlertSettings();
  Future<void> saveAlertSettings(UsageAlertSettings settings);
}

/// The Android side of usage alerts: settings copy, notifications, status.
abstract interface class UsageMonitorRepository {
  /// Pushes settings to the native side, which arms or cancels its one alarm.
  Future<void> sync(UsageMonitorConfig config);

  Future<UsageMonitorStatus> status();
  Future<NotificationAccess> notificationAccess();

  /// Shows the system prompt (Android 13+). Returns the resulting access.
  Future<NotificationAccess> requestNotificationPermission();
  Future<void> openNotificationSettings();

  /// True when Usage Access is granted.
  Future<bool> hasUsageAccess();
}

abstract interface class SettingsRepository {
  Stream<AppThemeMode> watchThemeMode();
  Future<void> setThemeMode(AppThemeMode mode);

  /// Height in centimetres, or null when not set.
  Stream<double?> watchHeightCm();
  Future<void> setHeightCm(double? heightCm);

  /// The user's own Google Books API key, kept on this device only. Null when
  /// not set.
  Stream<String?> watchBooksApiKey();
  Future<void> setBooksApiKey(String? key);

  /// The name shown on the Dashboard greeting. Null when not set.
  Stream<String?> watchDisplayName();
  Future<void> setDisplayName(String? name);

  /// The default unit system for new entries. Metric when not set.
  Stream<UnitSystem> watchUnitSystem();
  Future<void> setUnitSystem(UnitSystem system);

  /// Daily steps target, or null when not set.
  Stream<int?> watchStepsTarget();
  Future<void> setStepsTarget(int? steps);
}

/// Export, clearing and database facts. Every write goes through here so
/// related rows are removed in a safe order.
abstract interface class PersonalDataRepository {
  /// Row counts for [scope], shown before a clear.
  Future<List<DataCount>> countsFor(DataScope scope);

  /// Deletes [scope] only. Other modules' rows and settings are untouched,
  /// except that [DataScope.everything] also resets every setting.
  Future<void> clear(DataScope scope);

  /// The export as one JSON document. Credentials and caches are left out.
  Future<String> exportJson({required String appVersion});

  Future<DatabaseInfo> databaseInfo();
}

/// The personal library. Holds the user's own records only.
abstract interface class BookRepository {
  Stream<List<PersonalBook>> watchBooks();
  Stream<PersonalBook?> watchBook(int id);
  Future<PersonalBook?> getBook(int id);

  /// A book already in the library with the same Google Books volume ID, or
  /// the same ISBN-10 or ISBN-13.
  Future<PersonalBook?> findDuplicate({
    String? volumeId,
    String? isbn10,
    String? isbn13,
  });

  /// Adds a book unless it is a duplicate (see [findDuplicate]).
  Future<AddBookResult> addBook(BookDraft draft);

  /// Replaces the book's fields. Reading sessions are not touched.
  Future<void> updateBook(int id, BookDraft draft);

  /// Deletes the book. Its reading sessions stay in the history.
  Future<void> deleteBook(int id);

  Future<void> setFavourite(int id, bool value);

  /// Changes the status, adjusting dates and page as described in
  /// BookProgressRules.withStatus. No session is created or removed.
  Future<void> setStatus(int id, BookStatus status, {required DateTime today});

  /// Sets the current page by hand (a correction). No session is created or
  /// removed.
  Future<void> setCurrentPage(int id, int page, {required DateTime today});
}

/// Reading sessions: the source of truth for reading history.
abstract interface class ReadingSessionRepository {
  /// Every session, newest first.
  Stream<List<ReadingSession>> watchAll();

  Stream<List<ReadingSession>> watchForBook(int bookId);

  /// Records a session and moves the book's progress and status forward, in
  /// one transaction. Throws [SessionConflict] when the pages overlap a
  /// session already logged for that book and day, and [BookNotFound] when
  /// the book is gone.
  Future<int> logSession(int bookId, ReadingSessionDraft draft);

  /// Edits one session. The book's current page is left alone. Throws
  /// [SessionConflict] on overlap.
  Future<void> updateSession(int id, ReadingSessionDraft draft);

  /// Removes one session. The book's current page is left alone.
  Future<void> deleteSession(int id);
}

abstract interface class ReadingGoalRepository {
  Stream<ReadingGoals> watchGoals();

  /// A null value clears that goal.
  Future<void> saveGoals(ReadingGoals goals);
}

/// Book discovery through Google Books, with a local cache. This is for
/// finding books only: it never reads or writes personal reading records.
abstract interface class BookCatalogRepository {
  /// [query] is a built `q` value (see BookQueryBuilder). Returns the saved
  /// copy while it is fresh. If the request fails and an older saved copy
  /// exists, returns that with [BookSearchResult.offlineFallback] set.
  /// Otherwise throws [BookCatalogFailure].
  Future<BookSearchResult> search(
    String query, {
    int startIndex = 0,
    bool forceRefresh = false,
  });

  /// A volume seen in an earlier search, available offline.
  Future<BookVolume?> cachedVolume(String volumeId);
}

/// Read-only, per-day figures from every module, for the Insights page.
/// Nothing is written and nothing is estimated: days without a record are
/// simply absent.
abstract interface class InsightsRepository {
  /// Reads [span] (both ends included). Big tables are grouped by day in SQL
  /// so rows are not loaded one by one.
  Future<InsightsRawData> load(DatePeriod span);
}

/// AI Assistant settings. Kept apart from [SettingsRepository] so existing
/// settings code is untouched. AI is off until [enable] is called.
abstract interface class AiSettingsRepository {
  Stream<AiSettings> watch();
  Future<AiSettings> read();

  /// Turns AI on. Pass [externalConsentVersion] only when the user has just
  /// agreed to external requests.
  Future<void> enable({int? externalConsentVersion});

  /// Records consent to external requests.
  Future<void> grantExternalConsent(int version);

  /// Turns AI off and withdraws consent, so the next external request needs
  /// consent again.
  Future<void> disable();
  Future<void> setReviewBeforeSend(bool value);
  Future<void> setProviderId(String? id);
}

/// AI conversations, stored on this device only.
abstract interface class AiConversationRepository {
  /// Newest activity first.
  Stream<List<AiConversation>> watchConversations();

  /// Oldest first.
  Stream<List<AiChatMessage>> watchMessages(int conversationId);

  Future<int> createConversation(String title);

  Future<int> addMessage({
    required int conversationId,
    required AiRole role,
    required String body,
    String? providerId,
    AiMessageDetails? details,
    String? payload,
  });

  /// Deletes this conversation and its messages. Nothing else.
  Future<void> deleteConversation(int id);
}
