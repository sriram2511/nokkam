import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_routes.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../domain/models/nutrition.dart';
import '../providers/dashboard_providers.dart';
import 'dashboard_primitives.dart';

class NutritionSummaryCard extends ConsumerWidget {
  const NutritionSummaryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(nutritionSummaryProvider);
    void openNutrition() => AppNavigator.open(context, AppRoute.nutrition);

    return DashboardCard(
      onTap: openNutrition,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Nutrition',
            actionLabel: 'Log food',
            onAction: openNutrition,
          ),
          const SizedBox(height: AppSpacing.sm),
          async.when(
            loading: () => const SectionLoading(),
            error: (_, _) => InlineError(
              message: "Couldn't load nutrition.",
              onRetry: () => ref.invalidate(nutritionSummaryProvider),
            ),
            data: (s) => _Body(summary: s),
          ),
        ],
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.summary});

  final NutritionDailySummary summary;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final s = summary;
    final remaining = s.remainingCalories;

    if (!s.hasMeals) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'No meals logged today.',
            style: text.bodyMedium?.copyWith(color: p.textSecondary),
          ),
          if (s.hasTarget)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                'Target ${formatInt(s.targetCalories!)} kcal',
                style: text.bodySmall,
              ),
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              formatInt(s.calories),
              style: text.titleMedium?.copyWith(fontSize: 22),
            ),
            const SizedBox(width: AppSpacing.xs),
            Text(
              s.hasTarget ? '/ ${formatInt(s.targetCalories!)} kcal' : 'kcal',
              style: text.bodyMedium?.copyWith(color: p.textSecondary),
            ),
          ],
        ),
        if (s.calorieFraction != null) ...[
          const SizedBox(height: AppSpacing.sm),
          ThinProgressBar(value: s.calorieFraction!),
          const SizedBox(height: AppSpacing.sm),
          Text(
            remaining! >= 0
                ? '${formatInt(remaining)} kcal remaining'
                : '${formatInt(-remaining)} kcal over target',
            style: text.bodySmall,
          ),
        ] else ...[
          const SizedBox(height: AppSpacing.xs),
          Text('No calorie target set.', style: text.bodySmall),
        ],
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            _Macro(label: 'Protein', grams: s.proteinG),
            _Macro(label: 'Carbs', grams: s.carbsG),
            _Macro(label: 'Fat', grams: s.fatG),
            _Macro(label: 'Fibre', grams: s.fibreG),
          ],
        ),
      ],
    );
  }
}

class _Macro extends StatelessWidget {
  const _Macro({required this.label, required this.grams});

  final String label;
  final double grams;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${formatInt(grams)} g', style: text.titleSmall),
          Text(label, style: text.bodySmall),
        ],
      ),
    );
  }
}
