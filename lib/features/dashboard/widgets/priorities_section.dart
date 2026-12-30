import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_routes.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../data/providers.dart';
import '../../discipline/priority_form_sheet.dart';
import '../providers/dashboard_providers.dart';
import 'completable_row.dart';
import 'dashboard_primitives.dart';

class PrioritiesSection extends ConsumerWidget {
  const PrioritiesSection({super.key});

  static const _maxVisible = 5;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(todayPrioritiesProvider);
    final items = async.value ?? const [];
    final done = items.where((p) => p.isCompleted).length;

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
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: SectionHeader(
              title: "Today's priorities",
              trailingText: items.isEmpty ? null : '$done/${items.length}',
              actionLabel: 'View all',
              onAction: () => AppNavigator.open(context, AppRoute.discipline),
            ),
          ),
          async.when(
            loading: () => const SectionLoading(),
            error: (_, _) => Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: InlineError(
                message: "Couldn't load priorities.",
                onRetry: () => ref.invalidate(todayPrioritiesProvider),
              ),
            ),
            data: (list) {
              if (list.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.sm),
                  child: EmptyHint(
                    message: 'No priorities today.',
                    actionLabel: 'Add priority',
                    onAction: () => showPriorityFormSheet(context),
                  ),
                );
              }
              return Column(
                children: [
                  for (final p in list.take(_maxVisible))
                    CompletableRow(
                      key: ValueKey('priority-${p.id}'),
                      title: p.title,
                      subtitle: p.category.label,
                      completed: p.isCompleted,
                      onToggle: (v) => runGuarded(
                        context,
                        () => ref
                            .read(priorityRepositoryProvider)
                            .setCompleted(p.id, completed: v),
                      ),
                      onTap: () => showPriorityFormSheet(context, priority: p),
                    ),
                  if (list.length > _maxVisible)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () =>
                            AppNavigator.open(context, AppRoute.discipline),
                        child: Text('+${list.length - _maxVisible} more'),
                      ),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => showPriorityFormSheet(context),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add priority'),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
