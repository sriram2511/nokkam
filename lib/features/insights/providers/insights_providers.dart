import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart';
import '../../../domain/models/insights.dart';
import '../../../domain/models/insights_range.dart';
import '../../../domain/services/insights_engine.dart';
import '../../dashboard/providers/dashboard_providers.dart';

/// The chosen preset, and the dates last picked for Custom.
class InsightsSelection {
  const InsightsSelection({
    this.preset = InsightsPreset.week,
    this.customFrom,
    this.customTo,
  });

  final InsightsPreset preset;
  final DateTime? customFrom;
  final DateTime? customTo;
}

class InsightsSelectionNotifier extends Notifier<InsightsSelection> {
  @override
  InsightsSelection build() => const InsightsSelection();

  void selectPreset(InsightsPreset preset) {
    state = InsightsSelection(
      preset: preset,
      customFrom: state.customFrom,
      customTo: state.customTo,
    );
  }

  /// Throws [ArgumentError] for a range longer than 12 months, a reversed
  /// range or one that ends after today. State is left unchanged then.
  void selectCustom(DateTime from, DateTime to) {
    final today = ref.read(todayProvider);
    InsightsRange.custom(from, to, today); // Validates.
    state = InsightsSelection(
      preset: InsightsPreset.custom,
      customFrom: from,
      customTo: to,
    );
  }
}

final insightsSelectionProvider =
    NotifierProvider<InsightsSelectionNotifier, InsightsSelection>(
      InsightsSelectionNotifier.new,
    );

final insightsRangeProvider = Provider<InsightsRange>((ref) {
  final today = ref.watch(todayProvider);
  final s = ref.watch(insightsSelectionProvider);
  return InsightsRange.of(s.preset, today, from: s.customFrom, to: s.customTo);
});

/// Reads the stored figures for the range and builds the report. Leaving the
/// page drops it, so it is always rebuilt from the database.
final insightsReportProvider = FutureProvider.autoDispose<InsightsReport>((
  ref,
) async {
  final range = ref.watch(insightsRangeProvider);
  final today = ref.watch(todayProvider);
  final data = await ref.watch(insightsRepositoryProvider).load(range.span);
  return InsightsEngine.build(data: data, range: range, today: today);
});
