import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../domain/models/routine.dart';
import '../../dashboard/widgets/dashboard_primitives.dart';
import '../../health/widgets/health_common.dart';
import '../providers/discipline_providers.dart';
import '../routine_detail_page.dart';
import '../sheets/routine_form_sheet.dart';
import '../widgets/discipline_common.dart';

/// Manage routines. Daily tracking happens on the Today tab.
class RoutinesTab extends ConsumerWidget {
  const RoutinesTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final routines = ref.watch(routinesTodayProvider);
    return DisciplineScroll(
      children: [
        AsyncSection<List<RoutineDay>>(
          value: routines,
          onRetry: () => ref.invalidate(routinesTodayProvider),
          builder: (list) {
            if (list.isEmpty) {
              return HealthCard(
                child: EmptyHint(
                  message:
                      'No routines yet. A routine is an ordered list of steps '
                      'that resets every day.',
                  actionLabel: 'Add routine',
                  onAction: () => showRoutineFormSheet(context),
                ),
              );
            }
            return Column(
              children: [
                for (var i = 0; i < list.length; i++) ...[
                  if (i > 0) const SizedBox(height: AppSpacing.md),
                  _RoutineTile(day: list[i]),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

class _RoutineTile extends StatelessWidget {
  const _RoutineTile({required this.day});

  final RoutineDay day;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final r = day.routine;
    final steps = day.total == 1 ? '1 step' : '${day.total} steps';
    return DashboardCard(
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => RoutineDetailPage(routineId: r.id)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(r.name, style: text.titleMedium)),
              TagLabel(r.kind.label),
              Icon(Icons.chevron_right, color: p.textSecondary),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            day.total == 0
                ? 'No steps yet'
                : '$steps · ${day.completedCount} done today',
            style: text.bodySmall,
          ),
          if (day.total > 0) ...[
            const SizedBox(height: AppSpacing.sm),
            ThinProgressBar(value: day.fraction),
          ],
        ],
      ),
    );
  }
}
