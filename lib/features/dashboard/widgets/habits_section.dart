import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_routes.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../data/providers.dart';
import '../../discipline/habit_form_sheet.dart';
import '../providers/dashboard_providers.dart';
import 'completable_row.dart';
import 'dashboard_primitives.dart';

class HabitsSection extends ConsumerWidget {
  const HabitsSection({super.key});

  static const _maxVisible = 6;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(habitEntriesProvider);
    final items = async.value ?? const [];
    final done = items.where((e) => e.completed).length;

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
              title: "Today's habits",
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
                message: "Couldn't load habits.",
                onRetry: () => ref.invalidate(habitEntriesProvider),
              ),
            ),
            data: (list) {
              if (list.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.sm),
                  child: EmptyHint(
                    message: 'No habits yet. Add your first habit.',
                    actionLabel: 'Add habit',
                    onAction: () => showHabitFormSheet(context),
                  ),
                );
              }
              final today = ref.read(todayProvider);
              return Column(
                children: [
                  for (final e in list.take(_maxVisible))
                    CompletableRow(
                      key: ValueKey('habit-${e.habit.id}'),
                      title: e.habit.name,
                      completed: e.completed,
                      onToggle: (v) => runGuarded(
                        context,
                        () => ref
                            .read(habitRepositoryProvider)
                            .setCompleted(e.habit.id, today, completed: v),
                      ),
                      onTap: () => showHabitFormSheet(context, habit: e.habit),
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
                      onPressed: () => showHabitFormSheet(context),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add habit'),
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
