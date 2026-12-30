import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/date_utils.dart';
import '../../data/providers.dart';
import '../../domain/models/priority.dart';
import '../../domain/services/discipline_rules.dart';
import '../dashboard/providers/dashboard_providers.dart';
import '../shared/sheet_utils.dart';
import 'widgets/discipline_common.dart';

/// Add a priority (for today by default), or edit or delete one when
/// [priority] is given. Editing the planned day is how a priority is moved.
Future<void> showPriorityFormSheet(BuildContext context, {Priority? priority}) {
  return showFormSheet<void>(
    context,
    builder: (_) => PriorityFormSheet(priority: priority),
  );
}

class PriorityFormSheet extends ConsumerStatefulWidget {
  const PriorityFormSheet({super.key, this.priority});

  final Priority? priority;

  @override
  ConsumerState<PriorityFormSheet> createState() => _PriorityFormSheetState();
}

class _PriorityFormSheetState extends ConsumerState<PriorityFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.priority?.title);
  late final _description = TextEditingController(
    text: widget.priority?.description,
  );
  late PriorityCategory _category =
      widget.priority?.category ?? PriorityCategory.personal;
  late PriorityLevel _level = widget.priority?.level ?? PriorityLevel.medium;
  late DateTime _day = widget.priority?.date ?? ref.read(todayProvider);
  late DateTime? _due = widget.priority?.dueDate;
  bool _saving = false;
  String? _error;

  bool get _isEditing => widget.priority != null;

  @override
  void dispose() {
    _title.dispose();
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

  Future<DateTime?> _pick(DateTime initial) {
    final today = ref.read(todayProvider);
    final first = initial.isBefore(today) ? initial : today;
    return showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: addDays(first, -365),
      lastDate: addDays(today, 730),
    );
  }

  Future<void> _pickDay() async {
    final picked = await _pick(_day);
    if (picked != null) setState(() => _day = dateOnly(picked));
  }

  Future<void> _pickDue() async {
    final picked = await _pick(_due ?? _day);
    if (picked != null) setState(() => _due = dateOnly(picked));
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final dueError = validateDueDate(planned: _day, due: _due);
    if (dueError != null) {
      setState(() => _error = dueError);
      return;
    }
    final repo = ref.read(priorityRepositoryProvider);
    await _run(() async {
      if (_isEditing) {
        await repo.updatePriority(
          widget.priority!.id,
          title: _title.text,
          category: _category,
          day: _day,
          description: _description.text,
          level: _level,
          dueDate: _due,
        );
      } else {
        await repo.addPriority(
          title: _title.text,
          category: _category,
          day: _day,
          description: _description.text,
          level: _level,
          dueDate: _due,
        );
      }
    });
  }

  Future<void> _delete() async {
    final ok = await confirmDestructive(
      context,
      title: 'Delete priority?',
      message: 'This cannot be undone.',
      confirmLabel: 'Delete',
    );
    if (!ok || !mounted) return;
    await _run(
      () => ref
          .read(priorityRepositoryProvider)
          .deletePriority(widget.priority!.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _isEditing ? 'Edit priority' : 'Add priority',
            style: text.titleMedium,
          ),
          const SizedBox(height: AppSpacing.lg),
          TextFormField(
            controller: _title,
            autofocus: !_isEditing,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 120,
            decoration: const InputDecoration(labelText: 'Title'),
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Enter a title' : null,
          ),
          const SizedBox(height: AppSpacing.sm),
          TextFormField(
            controller: _description,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 300,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Description (optional)',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text('Level', style: text.labelMedium),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              for (final l in PriorityLevel.values)
                ChoiceChip(
                  label: Text(l.label),
                  selected: l == _level,
                  onSelected: (_) => setState(() => _level = l),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Text('Category', style: text.labelMedium),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final c in PriorityCategory.values)
                ChoiceChip(
                  label: Text(c.label),
                  selected: c == _category,
                  onSelected: (_) => setState(() => _category = c),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          DateField(label: 'Planned day', value: _day, onPick: _pickDay),
          const SizedBox(height: AppSpacing.md),
          DateField(
            label: 'Due date (optional)',
            value: _due,
            onPick: _pickDue,
            onClear: () => setState(() => _due = null),
            placeholder: 'No due date',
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
            child: Text(_isEditing ? 'Save changes' : 'Add priority'),
          ),
          if (_isEditing)
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: context.palette.danger,
              ),
              onPressed: _saving ? null : _delete,
              child: const Text('Delete priority'),
            ),
        ],
      ),
    );
  }
}
