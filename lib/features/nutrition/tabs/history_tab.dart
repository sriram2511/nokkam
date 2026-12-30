import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/providers.dart';
import '../../../domain/models/meal.dart';
import '../../../domain/models/nutrients.dart';
import '../../dashboard/widgets/dashboard_primitives.dart';
import '../../health/tabs/tab_scroll.dart';
import '../../health/widgets/health_common.dart';
import '../providers/nutrition_providers.dart';

/// Days with logged meals, newest first. Tapping a day opens it.
class HistoryTab extends ConsumerWidget {
  const HistoryTab({super.key, required this.onOpenDay});

  final ValueChanged<DateTime> onOpenDay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(nutritionHistoryProvider);
    final now = ref.watch(clockProvider)();

    return TabScroll(
      children: [
        AsyncSection<List<DayTotals>>(
          value: async,
          loadingHeight: 160,
          onRetry: () => ref.invalidate(nutritionHistoryProvider),
          builder: (days) {
            if (days.isEmpty) {
              return const DashboardCard(
                child: EmptyHint(
                  message:
                      'No meals logged in the last $nutritionHistoryDays days.',
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < days.length; i++) ...[
                  if (i > 0) const SizedBox(height: AppSpacing.md),
                  _DayRow(
                    totals: days[i],
                    now: now,
                    onTap: () => onOpenDay(days[i].day),
                  ),
                ],
              ],
            );
          },
        ),
        Text(
          'Showing the last $nutritionHistoryDays days. Use the date picker on '
          'the Day tab for older days.',
          style: Theme.of(context).textTheme.labelMedium,
        ),
      ],
    );
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow({required this.totals, required this.now, required this.onTap});

  final DayTotals totals;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final t = totals.totals;
    final count = totals.entries.length;

    String g(NutrientKind k) => trimDecimal(t.valueOf(k));

    return DashboardCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${relativeDayLabel(totals.day, now)} · '
                  '${formatLongDate(totals.day)}',
                  style: text.titleSmall,
                ),
              ),
              Text(
                '${formatInt(t.valueOf(NutrientKind.calories))} kcal',
                style: text.titleSmall,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            [
              for (final k in NutrientKind.values.skip(1))
                '${k.label} ${g(k)} ${k.unit}',
            ].join(' · '),
            style: text.bodySmall,
          ),
          Text(
            '$count ${count == 1 ? 'entry' : 'entries'}'
            '${t.incompleteKinds.isEmpty ? '' : ' · some values not recorded'}',
            style: text.labelMedium?.copyWith(color: p.textSecondary),
          ),
        ],
      ),
    );
  }
}
