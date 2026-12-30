import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart';
import '../../../domain/models/health_integration.dart';
import '../../../domain/models/health_metric.dart';
import '../../../domain/models/sleep.dart';
import '../../../domain/models/workout.dart';
import '../../../domain/services/bmi_calculator.dart';
import '../../../domain/services/daily_aggregator.dart';
import '../../../domain/services/health_sync_service.dart';
import '../../dashboard/providers/dashboard_providers.dart';

/// How many days of records the Health page loads. Charts use up to 90 days
/// and the history lists show the same window.
const healthWindowDays = 365;

DateTime _windowStart(DateTime today) =>
    DateTime(today.year, today.month, today.day - (healthWindowDays - 1));

/// Records of one type for the last [healthWindowDays] days, newest first.
final healthMetricsProvider =
    StreamProvider.family<List<HealthMetric>, HealthMetricType>((ref, type) {
      final today = ref.watch(todayProvider);
      return ref
          .watch(healthRepositoryProvider)
          .watchRange(type, from: _windowStart(today), to: today);
    });

/// Imported sleep sessions whose wake day is in the health window.
final healthSleepSessionsProvider = StreamProvider<List<SleepSession>>((ref) {
  final today = ref.watch(todayProvider);
  return ref
      .watch(healthRepositoryProvider)
      .watchSleepSessions(from: _windowStart(today), to: today);
});

final workoutsProvider = StreamProvider<List<Workout>>((ref) {
  final today = ref.watch(todayProvider);
  return ref
      .watch(workoutRepositoryProvider)
      .watchRange(from: _windowStart(today), to: today);
});

/// Height in centimetres. Null data means not set.
final heightCmProvider = StreamProvider<double?>(
  (ref) => ref.watch(settingsRepositoryProvider).watchHeightCm(),
);

/// Unit of the most recent weight record. Charts and averages use it so
/// older entries in another unit are converted, not rewritten.
final weightDisplayUnitProvider = Provider<WeightUnit>((ref) {
  final records = ref.watch(healthMetricsProvider(HealthMetricType.weight));
  final latest = records.value?.firstOrNull;
  return latest == null ? WeightUnit.kg : WeightUnit.fromLabel(latest.unit);
});

/// One value per day for a metric type, oldest first.
final dailySeriesProvider =
    Provider.family<AsyncValue<List<DailyValue>>, HealthMetricType>((
      ref,
      type,
    ) {
      final records = ref.watch(healthMetricsProvider(type));
      final unit = type == HealthMetricType.weight
          ? ref.watch(weightDisplayUnitProvider)
          : null;
      return records.whenData(
        (list) => DailyAggregator.byDay(list, weightUnit: unit),
      );
    });

/// BMI from the latest weight and the stored height. Null when either is
/// missing.
final bmiProvider = Provider<AsyncValue<BmiResult?>>((ref) {
  final weights = ref.watch(healthMetricsProvider(HealthMetricType.weight));
  final height = ref.watch(heightCmProvider);
  if (weights.hasError) return AsyncError(weights.error!, weights.stackTrace!);
  if (height.hasError) return AsyncError(height.error!, height.stackTrace!);
  if (!weights.hasValue || !height.hasValue) return const AsyncLoading();

  final series = DailyAggregator.byDay(weights.value!);
  final latest = series.lastOrNull?.primary;
  return AsyncData(
    BmiCalculator.calculate(
      weight: latest?.value,
      weightUnit: WeightUnit.fromLabel(latest?.unit ?? 'kg'),
      heightCm: height.value,
    ),
  );
});

final healthDataAvailabilityProvider = FutureProvider<HealthDataAvailability>(
  (ref) => ref.watch(healthDataSourceProvider).availability(),
);

/// What the Health Connect card and the Integrations page show. Re-read after
/// connect, sync or disconnect.
final healthConnectStatusProvider =
    FutureProvider.autoDispose<HealthConnectStatus>((ref) async {
      final source = ref.watch(healthDataSourceProvider);
      final store = ref.watch(keyValueStoreProvider);
      final availability = await source.availability();
      final usable =
          availability == HealthDataAvailability.ready ||
          availability == HealthDataAvailability.permissionNeeded;
      final granted = usable ? await source.grantedKinds() : <HealthDataKind>{};
      final lastSync = DateTime.tryParse(
        await store.read(HealthSyncService.lastSyncKey) ?? '',
      );
      return HealthConnectStatus(
        availability: availability,
        grantedKinds: granted,
        lastSyncAt: lastSync,
        lastError: await store.read(HealthSyncService.errorKey),
      );
    });

/// Progress and the last message from a connect, sync or disconnect.
class HealthActionState {
  const HealthActionState({this.busy = false, this.message});

  final bool busy;
  final String? message;
}

/// Runs the user-initiated Health Connect actions. Nothing starts on its own.
class HealthConnectActions extends Notifier<HealthActionState> {
  @override
  HealthActionState build() => const HealthActionState();

  /// Asks for the given kinds. With no kinds, asks for every data type the
  /// Health page uses. The sleep tab passes only sleep.
  Future<void> connect({Set<HealthDataKind>? kinds}) => _run(() async {
    final source = ref.read(healthDataSourceProvider);
    await source.requestAccess(kinds: kinds);
    final granted = await source.grantedKinds();
    final wanted = kinds ?? HealthDataKind.values.toSet();
    return granted.intersection(wanted).isEmpty
        ? 'No data types were allowed. Allow at least one to connect.'
        : 'Connected. Tap Sync now to import the last 30 days.';
  });

  Future<void> sync() => _run(() async {
    final result = await ref.read(healthSyncServiceProvider).sync();
    if (result.complete) {
      return 'Synced. ${result.written} records added or updated, '
          '${result.removed} removed.';
    }
    final names = result.failedKinds.map((k) => k.label).join(', ');
    return 'Partly synced. Could not read $names. Try again later.';
  });

  Future<void> disconnect() => _run(() async {
    await ref.read(healthSyncServiceProvider).disconnect();
    return 'Disconnected. Records already imported stay on this device.';
  });

  Future<void> _run(Future<String> Function() action) async {
    state = const HealthActionState(busy: true);
    String message;
    try {
      message = await action();
    } on HealthSyncException catch (e) {
      message = e.message;
    } catch (_) {
      message = 'Something went wrong. Try again.';
    }
    state = HealthActionState(message: message);
    ref.invalidate(healthConnectStatusProvider);
    ref.invalidate(healthDataAvailabilityProvider);
  }
}

final healthConnectActionsProvider =
    NotifierProvider<HealthConnectActions, HealthActionState>(
      HealthConnectActions.new,
    );

/// The value for today, if one exists.
final todayValueProvider =
    Provider.family<AsyncValue<DailyValue?>, HealthMetricType>((ref, type) {
      final today = ref.watch(todayProvider);
      return ref
          .watch(dailySeriesProvider(type))
          .whenData((s) => s.where((v) => v.day == today).firstOrNull);
    });

/// The most recent day that has a value.
final latestValueProvider =
    Provider.family<AsyncValue<DailyValue?>, HealthMetricType>(
      (ref, type) =>
          ref.watch(dailySeriesProvider(type)).whenData((s) => s.lastOrNull),
    );
