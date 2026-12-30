import 'package:material_ui/material_ui.dart';

import '../../core/router/app_routes.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import '../discipline/habit_form_sheet.dart';
import '../discipline/priority_form_sheet.dart';
import '../health/sheets/workout_sheet.dart';
import '../health/weight_sheet.dart';
import '../learning/sheets/log_reading_sheet.dart';
import '../nutrition/sheets/meal_entry_sheet.dart';

/// Opens the quick-action sheet. Quick note opens a placeholder page until
/// its module exists.
Future<void> showQuickActions(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    builder: (sheetContext) {
      // Closes the sheet first, then runs the action against the page context.
      void run(void Function() action) {
        Navigator.of(sheetContext).pop();
        if (context.mounted) action();
      }

      final actions = <_QuickAction>[
        _QuickAction(
          Icons.restaurant_outlined,
          'Log meal',
          () => run(() => showMealEntrySheet(context)),
        ),
        _QuickAction(
          Icons.monitor_weight_outlined,
          'Log weight',
          () => run(() => showWeightSheet(context)),
        ),
        _QuickAction(
          Icons.fitness_center_outlined,
          'Log workout',
          () => run(() => showWorkoutSheet(context)),
        ),
        _QuickAction(
          Icons.menu_book_outlined,
          'Update reading progress',
          () => run(() => showLogReadingSheet(context)),
        ),
        _QuickAction(
          Icons.repeat,
          'Add habit',
          () => run(() => showHabitFormSheet(context)),
        ),
        _QuickAction(
          Icons.task_alt_outlined,
          'Add priority',
          () => run(() => showPriorityFormSheet(context)),
        ),
        _QuickAction(
          Icons.edit_note_outlined,
          'Quick note',
          () => run(() => AppNavigator.open(context, AppRoute.quickNote)),
        ),
      ];

      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                AppSpacing.sm,
              ),
              child: Text(
                'Quick actions',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final a in actions)
              ListTile(
                leading: Icon(a.icon, color: context.palette.textPrimary),
                title: Text(a.label),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                onTap: a.onTap,
              ),
          ],
        ),
      );
    },
  );
}

class _QuickAction {
  const _QuickAction(this.icon, this.label, this.onTap);
  final IconData icon;
  final String label;
  final VoidCallback onTap;
}
