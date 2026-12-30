import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/providers.dart';
import '../../../domain/models/priority.dart';
import '../../../domain/services/discipline_rules.dart';
import '../../dashboard/providers/dashboard_providers.dart';
import '../../dashboard/widgets/completable_row.dart';
import '../../dashboard/widgets/dashboard_primitives.dart';
import '../../health/widgets/health_common.dart';
import '../priority_form_sheet.dart';
import '../providers/discipline_providers.dart';
import '../widgets/discipline_common.dart';

/// Priorities grouped by state. Nothing moves between days automatically:
/// an unfinished past priority stays on its day and is marked overdue.
class PrioritiesTab extends ConsumerWidget {
  const PrioritiesTab({super.key});

  static const _completedShown = 15;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(allPrioritiesProvider);
    final today = ref.watch(todayProvider);

    return DisciplineScroll(
      children: [
        AsyncSection<List<Priority>>(
          value: all,
          onRetry: () => ref.invalidate(allPrioritiesProvider),
          builder: (list) {
            if (list.isEmpty) {
              return HealthCard(
                child: EmptyHint(
                  message: 'No priorities yet. Pick what matters today.',
                  actionLabel: 'Add priority',
                  onAction: () => showPriorityFormSheet(context),
                ),
              );
            }
            bool onDay(Priority p, bool Function(DateTime) test) =>
                test(dateOnly(p.date));
            final overdue = [
              for (final p in list)
                if (isPriorityOverdue(p, today)) p,
            ]..sort(comparePriorities);
            final dueToday = [
              for (final p in list)
                if (!p.isCompleted &&
                    !isPriorityOverdue(p, today) &&
                    onDay(p, (d) => d == today))
                  p,
            ]..sort(comparePriorities);
            final upcoming = [
              for (final p in list)
                if (!p.isCompleted && onDay(p, (d) => d.isAfter(today))) p,
            ]..sort(comparePriorities);
            final done = [
              for (final p in list)
                if (p.isCompleted) p,
            ]; // Already newest planned day first.

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Group(title: 'Overdue', items: overdue, today: today),
                _Group(title: 'Today', items: dueToday, today: today),
                _Group(title: 'Upcoming', items: upcoming, today: today),
                _Group(
                  title: 'Completed',
                  items: done.take(_completedShown).toList(),
                  today: today,
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _Group extends ConsumerWidget {
  const _Group({required this.title, required this.items, required this.today});

  final String title;
  final List<Priority> items;
  final DateTime today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: HealthCard(
        title: title,
        child: Column(
          children: [
            for (final p in items)
              CompletableRow(
                key: ValueKey('priority-row-${p.id}'),
                title: p.title,
                subtitle:
                    '${priorityCaption(p, today: today)} · '
                    'Planned ${formatShortDate(p.date, today: today)}',
                completed: p.isCompleted,
                trailing: isPriorityOverdue(p, today)
                    ? const TagLabel('Overdue', emphasis: true)
                    : null,
                onToggle: (v) => runGuarded(
                  context,
                  () => ref
                      .read(priorityRepositoryProvider)
                      .setCompleted(p.id, completed: v),
                ),
                onTap: () => showPriorityFormSheet(context, priority: p),
              ),
          ],
        ),
      ),
    );
  }
}
