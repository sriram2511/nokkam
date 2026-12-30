import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/date_utils.dart';
import '../../../data/providers.dart';
import '../../../domain/models/habit.dart';
import '../../../domain/models/health_metric.dart';
import '../../../domain/models/nutrition.dart';
import '../../../domain/models/priority.dart';
import '../../../domain/models/screen_time.dart';
import '../../../domain/services/daily_progress_calculator.dart';

/// The current local calendar day. Call [TodayNotifier.sync] when the app
/// resumes so every day-based query moves to the new day after midnight.
class TodayNotifier extends Notifier<DateTime> {
  @override
  DateTime build() => dateOnly(ref.read(clockProvider)());

  void sync() {
    final now = dateOnly(ref.read(clockProvider)());
    if (now != state) state = now;
  }
}

final todayProvider = NotifierProvider<TodayNotifier, DateTime>(
  TodayNotifier.new,
);

final habitEntriesProvider = StreamProvider<List<HabitEntry>>((ref) {
  final today = ref.watch(todayProvider);
  return ref.watch(habitRepositoryProvider).watchEntriesForDay(today);
});

final todayPrioritiesProvider = StreamProvider<List<Priority>>((ref) {
  final today = ref.watch(todayProvider);
  return ref.watch(priorityRepositoryProvider).watchForDay(today);
});

/// Combines habits and priorities. Loading until both have data.
final dailyProgressProvider = Provider<AsyncValue<DailyProgress>>((ref) {
  final habits = ref.watch(habitEntriesProvider);
  final priorities = ref.watch(todayPrioritiesProvider);

  if (habits.hasError) return AsyncError(habits.error!, habits.stackTrace!);
  if (priorities.hasError) {
    return AsyncError(priorities.error!, priorities.stackTrace!);
  }
  final h = habits.value;
  final p = priorities.value;
  if (h == null || p == null) return const AsyncLoading();

  final calculator = ref.watch(dailyProgressCalculatorProvider);
  return AsyncData(calculator.calculate(habits: h, priorities: p));
});

final latestMetricProvider =
    StreamProvider.family<HealthMetric?, HealthMetricType>((ref, type) {
      return ref.watch(healthRepositoryProvider).watchLatest(type);
    });

final recentWeightsProvider = StreamProvider<List<HealthMetric>>((ref) {
  return ref
      .watch(healthRepositoryProvider)
      .watchRecent(HealthMetricType.weight, limit: 5);
});

final nutritionSummaryProvider = StreamProvider<NutritionDailySummary>((ref) {
  final today = ref.watch(todayProvider);
  return ref.watch(nutritionRepositoryProvider).watchDailySummary(today);
});

/// Loads once, then only when [refresh] is called (pull to refresh, or the app
/// returning to the foreground). There is no timer or polling.
class ScreenTimeNotifier extends AsyncNotifier<ScreenTimeState> {
  @override
  Future<ScreenTimeState> build() =>
      ref.read(screenTimeRepositoryProvider).load();

  Future<void> refresh() async {
    // Keep the previous value on screen while reloading.
    state = await AsyncValue.guard(
      () => ref.read(screenTimeRepositoryProvider).load(),
    );
  }

  Future<void> openSettings() =>
      ref.read(screenTimeRepositoryProvider).openUsageAccessSettings();
}

final screenTimeProvider =
    AsyncNotifierProvider<ScreenTimeNotifier, ScreenTimeState>(
      ScreenTimeNotifier.new,
    );
