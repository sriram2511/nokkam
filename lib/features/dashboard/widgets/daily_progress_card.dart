import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../domain/services/daily_progress_calculator.dart';
import '../../discipline/habit_form_sheet.dart';
import '../../shared/sheet_utils.dart';
import '../providers/dashboard_providers.dart';
import 'dashboard_primitives.dart';

class DailyProgressCard extends ConsumerWidget {
  const DailyProgressCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(dailyProgressProvider);

    return DashboardCard(
      onTap: progress.value == null || progress.value!.isEmpty
          ? null
          : () => _showBreakdown(context, progress.value!),
      child: progress.when(
        loading: () => const SectionLoading(height: 96),
        error: (_, _) => const InlineError(
          message: 'Daily progress is unavailable right now.',
        ),
        data: (p) => p.isEmpty
            ? _Empty(onAddHabit: () => showHabitFormSheet(context))
            : _Content(
                progress: p,
                onBreakdown: () => _showBreakdown(context, p),
              ),
      ),
    );
  }

  void _showBreakdown(BuildContext context, DailyProgress p) {
    showFormSheet<void>(context, builder: (_) => _Breakdown(progress: p));
  }
}

class _Content extends StatelessWidget {
  const _Content({required this.progress, required this.onBreakdown});

  final DailyProgress progress;
  final VoidCallback onBreakdown;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Daily progress', style: text.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        Text('${progress.percent}%', style: text.displaySmall),
        const SizedBox(height: AppSpacing.md),
        ThinProgressBar(value: progress.fraction),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            Expanded(
              child: Text(
                '${progress.completed} of ${progress.total} activities completed.',
                style: text.bodyMedium?.copyWith(
                  color: context.palette.textSecondary,
                ),
              ),
            ),
            TextButton(onPressed: onBreakdown, child: const Text('Breakdown')),
          ],
        ),
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onAddHabit});

  final VoidCallback onAddHabit;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Daily progress', style: text.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        EmptyHint(
          message: 'No activities yet. Add a habit or priority to begin.',
          actionLabel: 'Add habit',
          onAction: onAddHabit,
        ),
      ],
    );
  }
}

class _Breakdown extends StatelessWidget {
  const _Breakdown({required this.progress});

  final DailyProgress progress;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Progress breakdown', style: text.titleMedium),
        const SizedBox(height: AppSpacing.lg),
        _line(
          context,
          'Habits',
          progress.habitsCompleted,
          progress.habitsTotal,
        ),
        _line(
          context,
          'Priorities',
          progress.prioritiesCompleted,
          progress.prioritiesTotal,
        ),
        const Divider(height: AppSpacing.xl),
        _line(context, 'Total', progress.completed, progress.total, bold: true),
        const SizedBox(height: AppSpacing.sm),
        Text('Each habit and priority counts equally.', style: text.bodySmall),
      ],
    );
  }

  Widget _line(
    BuildContext context,
    String label,
    int done,
    int total, {
    bool bold = false,
  }) {
    final text = Theme.of(context).textTheme;
    final style = bold ? text.titleSmall : text.bodyLarge;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text('$done of $total', style: style),
        ],
      ),
    );
  }
}
