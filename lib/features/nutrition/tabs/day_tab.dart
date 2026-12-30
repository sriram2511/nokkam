import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/providers.dart';
import '../../../domain/models/meal.dart';
import '../../health/tabs/tab_scroll.dart';
import '../../health/widgets/health_common.dart';
import '../providers/nutrition_providers.dart';
import '../sheets/meal_entry_sheet.dart';
import '../sheets/targets_sheet.dart';
import '../widgets/day_summary_card.dart';
import '../widgets/meal_group_card.dart';
import '../widgets/nutrition_common.dart';

/// The selected day: totals against targets, and meals grouped by type.
class DayTab extends ConsumerWidget {
  const DayTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(selectedNutritionDayProvider);
    final async = ref.watch(dayNutritionProvider);

    return TabScroll(
      children: [
        _DateNavigator(day: day),
        AsyncSection<DayNutrition>(
          value: async,
          loadingHeight: 160,
          onRetry: () => ref.invalidate(dayEntriesProvider),
          builder: (d) {
            final types = [
              ...MealType.loggable,
              if (d.entriesFor(MealType.other).isNotEmpty) MealType.other,
            ];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DaySummaryCard(
                  day: d,
                  onSetTargets: () => showTargetsSheet(context),
                ),
                for (final t in types) ...[
                  const SizedBox(height: AppSpacing.md),
                  MealGroupCard(
                    type: t,
                    entries: d.entriesFor(t),
                    onAdd: () => showMealEntrySheet(
                      context,
                      mealType: t == MealType.other ? null : t,
                      day: day,
                    ),
                    onEdit: (e) => showMealEntrySheet(context, initial: e),
                  ),
                ],
              ],
            );
          },
        ),
        const NutritionDisclaimer(),
      ],
    );
  }
}

class _DateNavigator extends ConsumerWidget {
  const _DateNavigator({required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    final today = dateOnly(now);
    final notifier = ref.read(selectedNutritionDayProvider.notifier);
    final text = Theme.of(context).textTheme;
    final isToday = day == today;

    Future<void> pick() async {
      final picked = await showDatePicker(
        context: context,
        initialDate: day,
        firstDate: DateTime(today.year - 5),
        lastDate: today,
      );
      if (picked != null) notifier.select(picked);
    }

    DateTime shifted(int days) => DateTime(day.year, day.month, day.day + days);

    return Row(
      children: [
        IconButton(
          tooltip: 'Previous day',
          icon: const Icon(Icons.chevron_left),
          onPressed: () => notifier.select(shifted(-1)),
        ),
        Expanded(
          child: InkWell(
            onTap: pick,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Column(
                children: [
                  Text(relativeDayLabel(day, now), style: text.titleMedium),
                  Text(
                    formatLongDate(day),
                    style: text.bodySmall?.copyWith(
                      color: context.palette.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Next day',
          icon: const Icon(Icons.chevron_right),
          onPressed: isToday ? null : () => notifier.select(shifted(1)),
        ),
      ],
    );
  }
}
