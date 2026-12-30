import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../domain/models/meal.dart';
import '../../../domain/models/nutrients.dart';
import '../../dashboard/widgets/dashboard_primitives.dart';

/// Calories, remaining calories and the four macro figures for one day.
class DaySummaryCard extends StatelessWidget {
  const DaySummaryCard({
    super.key,
    required this.day,
    required this.onSetTargets,
  });

  final DayNutrition day;
  final VoidCallback onSetTargets;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final consumed = day.totals.valueOf(NutrientKind.calories);
    final target = day.targets.calories;
    final remaining = day.remainingCalories;
    final fraction = day.fractionOf(NutrientKind.calories);
    final incomplete = day.totals.incompleteKinds;

    return DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // A Wrap, so large text sizes move the second part to a new line
          // instead of overflowing.
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: AppSpacing.xs,
            children: [
              Text(
                formatInt(consumed),
                style: text.titleMedium?.copyWith(fontSize: 28),
              ),
              Text(
                target == null ? 'kcal eaten' : 'of ${formatInt(target)} kcal',
                style: text.bodyMedium?.copyWith(color: p.textSecondary),
              ),
            ],
          ),
          if (fraction != null) ...[
            const SizedBox(height: AppSpacing.sm),
            ThinProgressBar(value: fraction),
            const SizedBox(height: AppSpacing.sm),
            Text(
              remaining! >= 0
                  ? '${formatInt(remaining)} kcal remaining'
                  : '${formatInt(-remaining)} kcal over target',
              style: text.bodyMedium,
            ),
          ] else ...[
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                Expanded(
                  child: Text('No calorie target set.', style: text.bodySmall),
                ),
                TextButton(
                  onPressed: onSetTargets,
                  child: const Text('Set targets'),
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(
                child: _Macro(day: day, kind: NutrientKind.protein),
              ),
              const SizedBox(width: AppSpacing.lg),
              Expanded(
                child: _Macro(day: day, kind: NutrientKind.carbs),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: _Macro(day: day, kind: NutrientKind.fat),
              ),
              const SizedBox(width: AppSpacing.lg),
              Expanded(
                child: _Macro(day: day, kind: NutrientKind.fibre),
              ),
            ],
          ),
          if (day.entries.isNotEmpty && incomplete.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              'Totals include only the values you recorded. Missing: '
              '${incomplete.map((k) => '${k.label.toLowerCase()} in ${day.totals.missingOf(k)}').join(', ')}.',
              style: text.labelMedium,
            ),
          ],
        ],
      ),
    );
  }
}

class _Macro extends StatelessWidget {
  const _Macro({required this.day, required this.kind});

  final DayNutrition day;
  final NutrientKind kind;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final value = day.totals.valueOf(kind);
    final target = day.targets.valueOf(kind);
    final fraction = day.fractionOf(kind);
    return Semantics(
      label:
          '${kind.label}, ${trimDecimal(value)} grams'
          '${target == null ? '' : ' of ${trimDecimal(target)}'}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // A Wrap, so the value drops under the label at large text sizes.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: AppSpacing.sm,
            children: [
              Text(kind.label, style: text.bodySmall),
              Text(
                target == null
                    ? '${trimDecimal(value)} g'
                    : '${trimDecimal(value)} / ${trimDecimal(target)} g',
                style: text.titleSmall,
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (fraction != null)
            ThinProgressBar(value: fraction)
          else
            const SizedBox(height: 6),
        ],
      ),
    );
  }
}
