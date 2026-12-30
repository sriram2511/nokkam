import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../domain/models/food.dart';
import '../../../domain/models/nutrients.dart';

/// "350 kcal", "12.5 g", or "—" when the value is unknown.
String formatNutrient(double? value, NutrientKind kind) {
  if (value == null) return '—';
  return kind == NutrientKind.calories
      ? '${formatInt(value)} kcal'
      : '${trimDecimal(value)} g';
}

/// Calories, Protein, Carbs, Fat and Fibre with full names and units. Unknown
/// values show "—", never zero.
String nutrientSummary(Nutrients n) => [
  for (final k in NutrientKind.values)
    '${k.label} ${formatNutrient(n.valueOf(k), k)}',
].join(' · ');

IconData nutrientIcon(NutrientKind kind) => switch (kind) {
  NutrientKind.calories => Icons.local_fire_department_outlined,
  NutrientKind.protein => Icons.fitness_center_outlined,
  NutrientKind.carbs => Icons.grain_outlined,
  NutrientKind.fat => Icons.water_drop_outlined,
  NutrientKind.fibre => Icons.eco_outlined,
};

/// "idli (39 g)", or "bowl (≈211 g)" when the weight was calculated.
String servingText(
  String label,
  double baseAmount,
  FoodBasis basis, {
  bool derived = false,
}) {
  final amount = baseAmount == baseAmount.roundToDouble()
      ? formatInt(baseAmount)
      : trimDecimal(baseAmount);
  return '$label (${derived ? '≈' : ''}$amount ${basis.unit})';
}

/// The per-serving nutrition block for the selected quantity. Calories have
/// their own highlighted row. The other four sit side by side with dividers,
/// or in a 2 × 2 grid on narrow screens.
class NutritionPanel extends StatelessWidget {
  const NutritionPanel({
    super.key,
    required this.nutrients,
    required this.forLabel,
  });

  final Nutrients nutrients;

  /// Describes the amount these values cover, for example "For 1.5 × idli".
  final String forLabel;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final calories = NutrientKind.calories;
    final others = [
      NutrientKind.protein,
      NutrientKind.carbs,
      NutrientKind.fat,
      NutrientKind.fibre,
    ];

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        border: Border.all(color: p.border),
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Nutrition (per serving)', style: text.titleSmall),
          const SizedBox(height: 2),
          Text(forLabel, style: text.labelMedium),
          const SizedBox(height: AppSpacing.md),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: p.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(nutrientIcon(calories), color: p.primary),
                const SizedBox(height: AppSpacing.xs),
                Text(calories.label, style: text.labelMedium),
                Text(
                  formatNutrient(nutrients.valueOf(calories), calories),
                  style: text.headlineSmall?.copyWith(color: p.primary),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          LayoutBuilder(
            builder: (context, constraints) {
              final tiles = [
                for (final k in others)
                  _NutrientTile(kind: k, value: nutrients.valueOf(k)),
              ];
              if (constraints.maxWidth < 300) {
                final half = (constraints.maxWidth - AppSpacing.md) / 2;
                return Wrap(
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.md,
                  children: [
                    for (final t in tiles) SizedBox(width: half, child: t),
                  ],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  children: [
                    for (var i = 0; i < tiles.length; i++) ...[
                      if (i > 0)
                        VerticalDivider(
                          width: AppSpacing.md,
                          thickness: 1,
                          color: p.border,
                        ),
                      Expanded(child: tiles[i]),
                    ],
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _NutrientTile extends StatelessWidget {
  const _NutrientTile({required this.kind, required this.value});

  final NutrientKind kind;
  final double? value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(nutrientIcon(kind), size: 18, color: p.textSecondary),
        const SizedBox(height: AppSpacing.xs),
        Text(kind.label, style: text.labelMedium),
        Text(
          formatNutrient(value, kind),
          style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

/// The per-100 reference for a food. Kept visually secondary, and labelled
/// with its own basis so it is not read as the selected serving.
class Per100Reference extends StatelessWidget {
  const Per100Reference({
    super.key,
    required this.unit,
    required this.nutrients,
  });

  /// "g" or "ml", the basis the food's values were given for.
  final String unit;
  final Nutrients nutrients;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Divider(height: 1, color: p.border),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Per 100 $unit',
          style: text.labelLarge?.copyWith(color: p.textSecondary),
        ),
        const SizedBox(height: 2),
        Text(
          'Reference for the whole food. Not the amount you logged.',
          style: text.labelMedium,
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.xs,
          children: [
            for (final k in NutrientKind.values)
              Text(
                '${k.label} ${formatNutrient(nutrients.valueOf(k), k)}',
                style: text.bodySmall?.copyWith(color: p.textSecondary),
              ),
          ],
        ),
      ],
    );
  }
}

/// Small label saying where a value came from.
class SourceChip extends StatelessWidget {
  const SourceChip({super.key, required this.label, this.highlight = false});

  final String label;

  /// True for dataset values, false for values the user typed.
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // Capped so a long dataset name shrinks (with an ellipsis) instead of
    // pushing a row past the screen edge.
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 120),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: highlight ? p.primary.withValues(alpha: 0.14) : p.muted,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            fontSize: 11,
            color: highlight ? p.primary : p.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// Reminder shown on Nutrition pages.
class NutritionDisclaimer extends StatelessWidget {
  const NutritionDisclaimer({super.key});

  @override
  Widget build(BuildContext context) {
    return Text(
      'Values come from the source shown on each food, or from what you '
      'typed. NOKKAM does not give dietary or medical advice.',
      style: Theme.of(context).textTheme.labelMedium,
    );
  }
}
