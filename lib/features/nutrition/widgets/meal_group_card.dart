import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../domain/models/meal.dart';
import '../../../domain/models/nutrients.dart';
import '../../../domain/services/nutrient_math.dart';
import '../../dashboard/widgets/dashboard_primitives.dart';
import 'nutrition_common.dart';

/// One meal type (for example Lunch) with its entries and calorie subtotal.
class MealGroupCard extends StatelessWidget {
  const MealGroupCard({
    super.key,
    required this.type,
    required this.entries,
    required this.onAdd,
    required this.onEdit,
  });

  final MealType type;
  final List<MealEntry> entries;
  final VoidCallback onAdd;
  final ValueChanged<MealEntry> onEdit;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final totals = NutrientTotals.of(entries.map((e) => e.nutrients));
    final kcal = totals.valueOf(NutrientKind.calories);

    return DashboardCard(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(type.label, style: text.titleMedium)),
              if (entries.isNotEmpty)
                Text('${formatInt(kcal)} kcal', style: text.bodyMedium),
              IconButton(
                tooltip: 'Add to ${type.label.toLowerCase()}',
                icon: const Icon(Icons.add),
                onPressed: onAdd,
              ),
            ],
          ),
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.only(
                bottom: AppSpacing.md,
                right: AppSpacing.md,
              ),
              child: Text(
                'Nothing logged.',
                style: text.bodyMedium?.copyWith(color: p.textSecondary),
              ),
            )
          else
            for (var i = 0; i < entries.length; i++) ...[
              if (i > 0) Divider(height: 1, color: p.border),
              _EntryRow(entry: entries[i], onTap: () => onEdit(entries[i])),
            ],
        ],
      ),
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry, required this.onTap});

  final MealEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final e = entry;
    final portion = e.quantity == null
        ? null
        : NutrientMath.describePortion(e.quantity!, e.servingLabel);
    final source = e.sourceLabel;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(
          top: AppSpacing.sm,
          bottom: AppSpacing.sm,
          right: AppSpacing.md,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.name, style: text.bodyLarge),
                  if (portion != null)
                    Text(
                      portion,
                      style: text.bodySmall?.copyWith(color: p.textSecondary),
                    ),
                  Text(nutrientSummary(e.nutrients), style: text.bodySmall),
                ],
              ),
            ),
            if (source != null) ...[
              const SizedBox(width: AppSpacing.sm),
              SourceChip(
                label: source,
                highlight: e.origin == EntryOrigin.dataset,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
