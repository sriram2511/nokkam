import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/date_utils.dart';
import '../../data/providers.dart';
import '../../domain/models/habit.dart';
import '../dashboard/providers/dashboard_providers.dart';
import '../shared/sheet_utils.dart';
import 'widgets/discipline_common.dart';

/// Add a habit, or edit, pause, archive or restore one when [habit] is given.
Future<void> showHabitFormSheet(BuildContext context, {Habit? habit}) {
  return showFormSheet<void>(
    context,
    builder: (_) => HabitFormSheet(habit: habit),
  );
}

class HabitFormSheet extends ConsumerStatefulWidget {
  const HabitFormSheet({super.key, this.habit});

  final Habit? habit;

  @override
  ConsumerState<HabitFormSheet> createState() => _HabitFormSheetState();
}

class _HabitFormSheetState extends ConsumerState<HabitFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.habit?.name);
  late final _description = TextEditingController(
    text: widget.habit?.description,
  );
  late HabitCategory _category = widget.habit?.category ?? HabitCategory.other;
  late int _mask = widget.habit?.weekdayMask ?? allWeekdays;
  late bool _selectedDays = !(widget.habit?.isDaily ?? true);
  late DateTime? _start =
      widget.habit?.startDate ?? (_isEditing ? null : _today);
  bool _saving = false;
  String? _error;

  bool get _isEditing => widget.habit != null;
  DateTime get _today => ref.read(todayProvider);

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save. Please try again.';
        });
      }
    }
  }

  Future<void> _pickStart() async {
    final initial = _start ?? _today;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: addDays(_today, 365),
    );
    if (picked != null) setState(() => _start = dateOnly(picked));
  }

  void _toggleDay(int weekday) {
    setState(() => _mask ^= weekdayBit(weekday));
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final mask = _selectedDays ? _mask : allWeekdays;
    if (!isValidWeekdayMask(mask)) {
      setState(() => _error = 'Select at least one day.');
      return;
    }
    final repo = ref.read(habitRepositoryProvider);
    await _run(() async {
      if (_isEditing) {
        await repo.updateHabit(
          widget.habit!.id,
          name: _name.text,
          description: _description.text,
          category: _category,
          weekdayMask: mask,
          startDate: _start,
        );
      } else {
        await repo.addHabit(
          name: _name.text,
          description: _description.text,
          category: _category,
          weekdayMask: mask,
          startDate: _start,
        );
      }
    });
  }

  Future<void> _togglePause() async {
    final habit = widget.habit!;
    await _run(
      () => ref
          .read(habitRepositoryProvider)
          .setActive(habit.id, active: !habit.isActive),
    );
  }

  Future<void> _archive() async {
    final ok = await confirmDestructive(
      context,
      title: 'Archive habit?',
      message: 'It will leave your daily list. Past completions are kept.',
      confirmLabel: 'Archive',
    );
    if (!ok || !mounted) return;
    await _run(
      () => ref.read(habitRepositoryProvider).archiveHabit(widget.habit!.id),
    );
  }

  Future<void> _restore() => _run(
    () => ref.read(habitRepositoryProvider).unarchiveHabit(widget.habit!.id),
  );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final habit = widget.habit;
    final archived = habit?.isArchived ?? false;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _isEditing ? 'Edit habit' : 'Add habit',
            style: text.titleMedium,
          ),
          const SizedBox(height: AppSpacing.lg),
          TextFormField(
            controller: _name,
            autofocus: !_isEditing,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            maxLength: 80,
            decoration: const InputDecoration(labelText: 'Name'),
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Enter a habit name' : null,
          ),
          const SizedBox(height: AppSpacing.sm),
          TextFormField(
            controller: _description,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 200,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Description (optional)',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text('Category', style: text.labelMedium),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final c in HabitCategory.values)
                ChoiceChip(
                  label: Text(c.label),
                  selected: c == _category,
                  onSelected: (_) => setState(() => _category = c),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Text('Frequency', style: text.labelMedium),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              ChoiceChip(
                label: const Text('Every day'),
                selected: !_selectedDays,
                onSelected: (_) => setState(() => _selectedDays = false),
              ),
              ChoiceChip(
                label: const Text('Selected days'),
                selected: _selectedDays,
                onSelected: (_) => setState(() {
                  _selectedDays = true;
                  if (_mask == allWeekdays) _mask = 0;
                }),
              ),
            ],
          ),
          if (_selectedDays) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (var d = 1; d <= 7; d++)
                  FilterChip(
                    label: Text(shortWeekdayName(d)),
                    selected: maskIncludes(_mask, d),
                    onSelected: (_) => _toggleDay(d),
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          DateField(
            label: 'Start date',
            value: _start,
            onPick: _pickStart,
            placeholder: 'From first completion',
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              _error!,
              style: text.bodySmall?.copyWith(color: context.palette.danger),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_isEditing ? 'Save changes' : 'Add habit'),
          ),
          if (_isEditing && archived)
            TextButton(
              onPressed: _saving ? null : _restore,
              child: const Text('Restore habit'),
            ),
          if (_isEditing && !archived) ...[
            TextButton(
              onPressed: _saving ? null : _togglePause,
              child: Text(habit!.isActive ? 'Pause habit' : 'Resume habit'),
            ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: context.palette.danger,
              ),
              onPressed: _saving ? null : _archive,
              child: const Text('Archive habit'),
            ),
          ],
        ],
      ),
    );
  }
}
