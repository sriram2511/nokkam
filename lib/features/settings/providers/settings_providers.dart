import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../data/providers.dart';
import '../../../domain/models/meal.dart';
import '../../../domain/models/personal_data.dart';
import '../../../domain/models/usage_history.dart';
import '../../../domain/models/user_preferences.dart';
import '../../../domain/models/book.dart';
import '../../dashboard/providers/dashboard_providers.dart';

// Height and Health Connect status are read from the Health providers, so
// there is one source for each.

final displayNameProvider = StreamProvider<String?>(
  (ref) => ref.watch(settingsRepositoryProvider).watchDisplayName(),
);

final unitSystemProvider = StreamProvider<UnitSystem>(
  (ref) => ref.watch(settingsRepositoryProvider).watchUnitSystem(),
);

final stepsTargetProvider = StreamProvider<int?>(
  (ref) => ref.watch(settingsRepositoryProvider).watchStepsTarget(),
);

/// Calorie and fibre targets in effect today.
final calorieFibreTargetsProvider =
    StreamProvider.autoDispose<NutritionTargetValues>((ref) {
      final today = ref.watch(todayProvider);
      return ref.watch(nutritionRepositoryProvider).watchTargets(today);
    });

final readingGoalsProvider = StreamProvider.autoDispose<ReadingGoals>(
  (ref) => ref.watch(readingGoalRepositoryProvider).watchGoals(),
);

/// The daily screen-time total target, or null when none is set.
final screenTimeTotalGoalProvider = StreamProvider.autoDispose<UsageGoal?>(
  (ref) => ref
      .watch(usageHistoryRepositoryProvider)
      .watchGoals()
      .map((goals) => goals.where((g) => g.isTotal).firstOrNull),
);

final usageAccessGrantedProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(usageMonitorRepositoryProvider).hasUsageAccess(),
);

final notificationAccessProvider =
    FutureProvider.autoDispose<NotificationAccess>(
      (ref) => ref.watch(usageMonitorRepositoryProvider).notificationAccess(),
    );

final databaseInfoProvider = FutureProvider.autoDispose<DatabaseInfo>(
  (ref) => ref.watch(personalDataRepositoryProvider).databaseInfo(),
);

/// Row counts for the clear confirmation. Re-read each time it is opened.
final clearCountsProvider = FutureProvider.autoDispose
    .family<List<DataCount>, DataScope>(
      (ref, scope) =>
          ref.watch(personalDataRepositoryProvider).countsFor(scope),
    );

/// App name and version from the platform, for About and the export.
final appInfoProvider = FutureProvider<PackageInfo>(
  (ref) => PackageInfo.fromPlatform(),
);
