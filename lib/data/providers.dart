import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../dev/mock_ai_provider.dart';
import '../domain/models/app_theme_mode.dart';
import '../domain/repositories/repositories.dart';
import '../domain/services/ai_assistant_service.dart';
import '../domain/services/ai_context_builder.dart';
import '../domain/services/ai_provider.dart';
import '../domain/services/bundled_food_service.dart';
import '../domain/services/daily_progress_calculator.dart';
import '../domain/services/health_sync_service.dart';
import 'ai/gemini_ai_provider.dart';
import 'ai/remote_ai_provider.dart';
import 'database/app_database.dart';
import 'health/health_connect_data_source.dart';
import 'repositories/android_screen_time_repository.dart';
import 'repositories/drift_ai_repositories.dart';
import 'repositories/drift_health_import_repository.dart';
import 'repositories/drift_key_value_store.dart';
import 'repositories/android_usage_monitor_repository.dart';
import 'books/google_books_api.dart';
import 'repositories/drift_book_catalog_repository.dart';
import 'repositories/drift_discipline_repositories.dart';
import 'repositories/drift_insights_repository.dart';
import 'repositories/drift_personal_data_repository.dart';
import 'repositories/drift_learning_repositories.dart';
import 'repositories/drift_nutrition_repositories.dart';
import 'repositories/drift_repositories.dart';
import 'repositories/drift_usage_repository.dart';
import 'repositories/system_food_file_source.dart';

/// Source of "now". Override in tests for deterministic dates.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase.open();
  ref.onDispose(db.close);
  return db;
});

final habitRepositoryProvider = Provider<HabitRepository>(
  (ref) => DriftHabitRepository(ref.watch(databaseProvider)),
);

final priorityRepositoryProvider = Provider<PriorityRepository>(
  (ref) => DriftPriorityRepository(ref.watch(databaseProvider)),
);

final routineRepositoryProvider = Provider<RoutineRepository>(
  (ref) => DriftRoutineRepository(ref.watch(databaseProvider)),
);

final personalGoalRepositoryProvider = Provider<PersonalGoalRepository>(
  (ref) => DriftPersonalGoalRepository(ref.watch(databaseProvider)),
);

final healthRepositoryProvider = Provider<HealthRepository>(
  (ref) => DriftHealthRepository(ref.watch(databaseProvider)),
);

final workoutRepositoryProvider = Provider<WorkoutRepository>(
  (ref) => DriftWorkoutRepository(ref.watch(databaseProvider)),
);

/// Health Connect through the `health` package. Android only. On other
/// platforms it reports not supported, and manual tracking is unaffected.
final healthDataSourceProvider = Provider<HealthDataSource>(
  (ref) => HealthConnectDataSource(),
);

final healthImportRepositoryProvider = Provider<HealthImportRepository>(
  (ref) => DriftHealthImportRepository(ref.watch(databaseProvider)),
);

/// Small app state such as sync progress, stored in the settings table.
final keyValueStoreProvider = Provider<KeyValueStore>(
  (ref) => DriftKeyValueStore(ref.watch(databaseProvider)),
);

final healthSyncServiceProvider = Provider<HealthSyncService>(
  (ref) => HealthSyncService(
    source: ref.watch(healthDataSourceProvider),
    imports: ref.watch(healthImportRepositoryProvider),
    store: ref.watch(keyValueStoreProvider),
    clock: ref.watch(clockProvider),
  ),
);

/// The food dataset bundled in assets/data. Override the asset reader in
/// tests.
final bundledFoodServiceProvider = Provider<BundledFoodService>(
  (ref) => BundledFoodService(
    foods: ref.watch(foodRepositoryProvider),
    store: ref.watch(keyValueStoreProvider),
    readAsset: () =>
        rootBundle.loadString('assets/data/nokkam_south_indian_foods_v1.json'),
  ),
);

final nutritionRepositoryProvider = Provider<NutritionRepository>(
  (ref) => DriftNutritionRepository(ref.watch(databaseProvider)),
);

final foodRepositoryProvider = Provider<FoodRepository>(
  (ref) => DriftFoodRepository(ref.watch(databaseProvider)),
);

/// Where food data files come from. Override in tests.
final foodFileSourceProvider = Provider<FoodFileSource>(
  (ref) => const SystemFoodFileSource(),
);

final bookRepositoryProvider = Provider<BookRepository>(
  (ref) => DriftBookRepository(ref.watch(databaseProvider)),
);

final readingSessionRepositoryProvider = Provider<ReadingSessionRepository>(
  (ref) => DriftReadingSessionRepository(ref.watch(databaseProvider)),
);

final readingGoalRepositoryProvider = Provider<ReadingGoalRepository>(
  (ref) => DriftReadingGoalRepository(ref.watch(databaseProvider)),
);

/// The one network entry point for book discovery. Override in tests so no
/// real request is made.
final booksTransportProvider = Provider<BooksTransport>(
  (ref) => const IoBooksTransport(),
);

/// Optional build-time key: `--dart-define=GOOGLE_BOOKS_API_KEY=...`. The key
/// saved in Settings takes priority. No key is stored in source.
const _buildTimeBooksKey = String.fromEnvironment('GOOGLE_BOOKS_API_KEY');

final bookCatalogRepositoryProvider = Provider<BookCatalogRepository>((ref) {
  final api = GoogleBooksApi(
    transport: ref.watch(booksTransportProvider),
    apiKey: () async {
      final saved = await ref
          .read(settingsRepositoryProvider)
          .watchBooksApiKey()
          .first;
      if (saved != null && saved.isNotEmpty) return saved;
      return _buildTimeBooksKey.isEmpty ? null : _buildTimeBooksKey;
    },
  );
  return DriftBookCatalogRepository(
    ref.watch(databaseProvider),
    api,
    clock: ref.watch(clockProvider),
  );
});
final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => DriftSettingsRepository(ref.watch(databaseProvider)),
);

/// Export, clearing and database facts for the Settings Data page.
final personalDataRepositoryProvider = Provider<PersonalDataRepository>(
  (ref) => DriftPersonalDataRepository(ref.watch(databaseProvider)),
);

final usageHistoryRepositoryProvider = Provider<UsageHistoryRepository>(
  (ref) => DriftUsageHistoryRepository(ref.watch(databaseProvider)),
);

final usageMonitorRepositoryProvider = Provider<UsageMonitorRepository>(
  (ref) => AndroidUsageMonitorRepository(),
);

/// Read-only per-day figures from every module, for the Insights page.
final insightsRepositoryProvider = Provider<InsightsRepository>(
  (ref) => DriftInsightsRepository(
    ref.watch(databaseProvider),
    health: ref.watch(healthRepositoryProvider),
    habits: ref.watch(habitRepositoryProvider),
    readingGoals: ref.watch(readingGoalRepositoryProvider),
    usage: ref.watch(usageHistoryRepositoryProvider),
    settings: ref.watch(settingsRepositoryProvider),
  ),
);

/// The single source of screen-time figures. Also stores snapshots.
final screenTimeRepositoryProvider = Provider<ScreenTimeRepository>(
  (ref) => AndroidScreenTimeRepository(
    history: ref.watch(usageHistoryRepositoryProvider),
    clock: ref.watch(clockProvider),
  ),
);

final dailyProgressCalculatorProvider = Provider<DailyProgressCalculator>(
  (ref) => const EqualWeightProgressCalculator(),
);

final themeModeProvider = StreamProvider<AppThemeMode>(
  (ref) => ref.watch(settingsRepositoryProvider).watchThemeMode(),
);

// -- AI Assistant -------------------------------------------------------------

final aiSettingsRepositoryProvider = Provider<AiSettingsRepository>(
  (ref) => DriftAiSettingsRepository(ref.watch(databaseProvider)),
);

final aiConversationRepositoryProvider = Provider<AiConversationRepository>(
  (ref) => DriftAiConversationRepository(
    ref.watch(databaseProvider),
    clock: ref.watch(clockProvider),
  ),
);

/// Where the AI backend is. Read from NOKKAM_AI_BACKEND_URL at build time.
/// No URL, key or secret is in source. Override in tests.
final aiBackendConfigProvider = Provider<AiBackendConfig>(
  (ref) => AiBackendConfig.fromEnvironment(debug: kDebugMode),
);

/// The one AI network entry point. Override in tests so no request is made.
final aiTransportProvider = Provider<AiTransport>(
  (ref) => const IoAiTransport(),
);

/// No authentication yet. Replace this one provider to add a per-install
/// token, Firebase App Check or Play Integrity.
final authTokenSourceProvider = Provider<AuthTokenSource>(
  (ref) => const NoAuthTokenSource(),
);

/// Where the Gemini key and model are. The key is read from the build
/// (`GEMINI_API_KEY`). Override in tests.
final geminiConfigProvider = Provider<GeminiConfig>(
  (ref) => GeminiConfig.fromEnvironment(),
);

/// The providers this build offers. Gemini comes first, so it is the default
/// when it is configured. The mock is added only when [kDebugMode] is true.
/// In a release build kDebugMode is a compile-time false, so the mock is
/// neither registered nor included.
final aiProviderRegistryProvider = Provider<AiProviderRegistry>(
  (ref) => AiProviderRegistry([
    GeminiAiProvider(
      config: ref.watch(geminiConfigProvider),
      transport: ref.watch(aiTransportProvider),
    ),
    RemoteAiProvider(
      config: ref.watch(aiBackendConfigProvider),
      transport: ref.watch(aiTransportProvider),
      auth: ref.watch(authTokenSourceProvider),
    ),
    if (kDebugMode) MockAiProvider(),
  ]),
);

final aiAssistantServiceProvider = Provider<AiAssistantService>(
  (ref) => AiAssistantService(
    contextBuilder: AiContextBuilder(
      insights: ref.watch(insightsRepositoryProvider),
      nutrition: ref.watch(nutritionRepositoryProvider),
    ),
    registry: ref.watch(aiProviderRegistryProvider),
    readSettings: ref.watch(aiSettingsRepositoryProvider).read,
    clock: ref.watch(clockProvider),
  ),
);
