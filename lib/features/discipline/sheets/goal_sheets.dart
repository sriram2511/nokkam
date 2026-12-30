import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/providers.dart';
import '../../../domain/models/personal_goal.dart';
import '../../../domain/services/discipline_rules.dart';
import '../../dashboard/providers/dashboard_providers.dart';
import '../../shared/sheet_utils.dart';
import '../widgets/discipline_common.dart';

/// Add a goal, or edit one when [goal] is given.
Future<void> showGoalFormSheet(BuildContext context, {PersonalGoal? goal}) {
  return showFormSheet<void>(
    context,
    builder: (_) => GoalFormSheet(goal: goal),
  );
}

class GoalFormSheet extends ConsumerStatefulWidget {
  const GoalFormSheet({super.key, this.goal});

  final PersonalGoal? goal;

  @override
  ConsumerState<GoalFormSheet> createState() => _GoalFormSheetState();
}

class _GoalFormSheetState extends ConsumerState<GoalFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.goal?.title);
  late final _description = TextEditingController(
    text: widget.goal?.description,
  );
  late DateTime? _target = widget.goal?.targetDate;
  bool _saving = false;
  String? _error;

  bool get _isEditing => widget.goal != null;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _pickTarget() async {
    final today = ref.read(todayProvider);
    final initial = _target ?? addDays(today, 90);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: initial.isBefore(today) ? initial : today,
      lastDate: addDays(today, 365 * 30),
    );
    if (picked != null) setState(() => _target = dateOnly(picked));
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final repo = ref.read(personalGoalRepositoryProvider);
    try {
      if (_isEditing) {
        await repo.updateGoal(
          widget.goal!.id,
          title: _title.text,
          description: _description.text,
          targetDate: _target,
        );
      } else {
        await repo.addGoal(
          title: _title.text,
          description: _description.text,
          targetDate: _target,
        );
      }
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

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_isEditing ? 'Edit goal' : 'Add goal', style: text.titleMedium),
          const SizedBox(height: AppSpacing.lg),
          TextFormField(
            controller: _title,
            autofocus: !_isEditing,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 120,
            decoration: const InputDecoration(labelText: 'Goal'),
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Enter a goal' : null,
          ),
          const SizedBox(height: AppSpacing.sm),
          TextFormField(
            controller: _description,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 300,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Description (optional)',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          DateField(
            label: 'Target date (optional)',
            value: _target,
            onPick: _pickTarget,
            onClear: () => setState(() => _target = null),
            placeholder: 'No target date',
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
            child: Text(_isEditing ? 'Save changes' : 'Add goal'),
          ),
        ],
      ),
    );
  }
}

/// Sets progress by hand. Only offered while a goal has no milestones.
Future<void> showGoalProgressSheet(BuildContext context, PersonalGoal goal) {
  return showFormSheet<void>(
    context,
    builder: (_) => _GoalProgressSheet(goal: goal),
  );
}

class _GoalProgressSheet extends ConsumerStatefulWidget {
  const _GoalProgressSheet({required this.goal});

  final PersonalGoal goal;

  @override
  ConsumerState<_GoalProgressSheet> createState() => _GoalProgressSheetState();
}

class _GoalProgressSheetState extends ConsumerState<_GoalProgressSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _value = TextEditingController(
    text: widget.goal.manualProgress.toString(),
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(personalGoalRepositoryProvider)
          .setManualProgress(widget.goal.id, int.parse(_value.text.trim()));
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

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Set progress', style: text.titleMedium),
          const SizedBox(height: AppSpacing.lg),
          TextFormField(
            controller: _value,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'Progress',
              suffixText: '%',
            ),
            validator: (v) =>
                validateGoalProgress(int.tryParse(v?.trim() ?? '')),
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
            child: const Text('Save progress'),
          ),
        ],
      ),
    );
  }
}
