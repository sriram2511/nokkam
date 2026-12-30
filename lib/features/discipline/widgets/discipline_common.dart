import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../domain/models/priority.dart';
import '../../dashboard/providers/dashboard_providers.dart';
import '../../dashboard/widgets/dashboard_primitives.dart';

/// Scrolling column of cards, shared by the Discipline tabs.
class DisciplineScroll extends StatelessWidget {
  const DisciplineScroll({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        96, // Clears the floating action button.
      ),
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.md),
          children[i],
        ],
      ],
    );
  }
}

/// A subtle streak marker: a small flame and the count. Hidden below 2, so a
/// single completion does not read as a streak.
class StreakBadge extends StatelessWidget {
  const StreakBadge({super.key, required this.streak});

  final int streak;

  @override
  Widget build(BuildContext context) {
    if (streak < 2) return const SizedBox.shrink();
    final p = context.palette;
    return Semantics(
      label: '$streak in a row',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.local_fire_department_outlined,
            size: 16,
            color: p.textSecondary,
          ),
          const SizedBox(width: 2),
          Text(
            '$streak',
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: p.textSecondary),
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
      ),
    );
  }
}

/// Small neutral tag, for example `Overdue` or `Paused`.
class TagLabel extends StatelessWidget {
  const TagLabel(this.text, {super.key, this.emphasis = false});

  final String text;

  /// Uses the danger colour. Reserved for overdue states.
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = emphasis ? p.danger : p.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: emphasis ? p.danger.withValues(alpha: 0.12) : p.muted,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(fontSize: 11, color: color),
      ),
    );
  }
}

/// A tappable date field with an optional clear button.
class DateField extends ConsumerWidget {
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onPick,
    this.onClear,
    this.placeholder = 'Not set',
  });

  final String label;
  final DateTime? value;
  final VoidCallback onPick;
  final VoidCallback? onClear;
  final String placeholder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final v = value;
    final today = ref.watch(todayProvider);
    return InkWell(
      onTap: onPick,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: v != null && onClear != null
              ? IconButton(
                  tooltip: 'Clear $label',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: onClear,
                )
              : const Icon(Icons.calendar_today_outlined, size: 18),
        ),
        child: Text(
          v == null ? placeholder : formatShortDate(v, today: today),
          style: Theme.of(context).textTheme.bodyLarge
              ?.copyWith(color: v == null ? p.textSecondary : p.textPrimary),
        ),
      ),
    );
  }
}

/// One progress line: label, percentage and a thin bar.
class LabeledBar extends StatelessWidget {
  const LabeledBar({
    super.key,
    required this.label,
    required this.fraction,
    required this.trailing,
  });

  final String label;
  final double fraction;
  final String trailing;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodyMedium,
              ),
            ),
            Text(trailing, style: text.labelMedium),
          ],
        ),
        const SizedBox(height: 6),
        ThinProgressBar(value: fraction),
      ],
    );
  }
}

/// `Work · High`, plus the due date when there is one.
String priorityCaption(Priority p, {DateTime? today}) {
  final parts = [p.category.label, p.level.label];
  final due = p.dueDate;
  if (due != null) parts.add('Due ${formatShortDate(due, today: today)}');
  return parts.join(' · ');
}

/// `Today`, `Tomorrow`, `In 5 days`, `3 days ago`, or the date for far ones.
String relativeTargetLabel(DateTime target, DateTime today) {
  final days = dateOnly(target).difference(dateOnly(today)).inDays;
  if (days == 0) return 'Today';
  if (days == 1) return 'Tomorrow';
  if (days == -1) return 'Yesterday';
  if (days > 1 && days <= 30) return 'In $days days';
  if (days < -1 && days >= -30) return '${-days} days ago';
  return formatShortDate(target, today: today);
}
