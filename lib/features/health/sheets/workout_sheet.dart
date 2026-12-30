import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/providers.dart';
import '../../../domain/models/workout.dart';
import '../../../domain/services/health_validators.dart';
import '../../../domain/services/weight_validator.dart';
import '../../shared/sheet_utils.dart';

/// Opens the workout form. Pass [initial] to edit a manual workout.
Future<void> showWorkoutSheet(BuildContext context, {Workout? initial}) {
  return showFormSheet<void>(
    context,
    builder: (_) => WorkoutSheet(initial: initial),
  );
}

class WorkoutSheet extends ConsumerStatefulWidget {
  const WorkoutSheet({super.key, this.initial});

  final Workout? initial;

  @override
  ConsumerState<WorkoutSheet> createState() => _WorkoutSheetState();
}

class _WorkoutSheetState extends ConsumerState<WorkoutSheet> {
  static const _maxNotes = 500;
  static const _maxLabel = 40;

  final _formKey = GlobalKey<FormState>();
  final _duration = TextEditingController();
  final _label = TextEditingController();
  final _notes = TextEditingController();

  WorkoutType _type = WorkoutType.walk;
  DateTime? _date;
  bool _saving = false;
  String? _error;

  DateTime get _now => ref.read(clockProvider)();

  @override
  void initState() {
    super.initState();
    final w = widget.initial;
    if (w != null) {
      _type = w.type;
      _date = dateOnly(w.startedAt);
      _duration.text = '${w.durationMinutes}';
      _label.text = w.customLabel ?? '';
      _notes.text = w.notes ?? '';
    }
  }

  @override
  void dispose() {
    _duration.dispose();
    _label.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickDate(DateTime current) async {
    final now = _now;
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(now.year - 5),
      lastDate: dateOnly(now),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  DateTime _startedAt(DateTime day) {
    final now = _now;
    final initial = widget.initial;
    if (initial != null && dateOnly(initial.startedAt) == day) {
      return initial.startedAt;
    }
    if (day == dateOnly(now)) return now;
    return DateTime(day.year, day.month, day.day, 12);
  }

  Future<void> _save(DateTime day) async {
    if (!_formKey.currentState!.validate()) return;
    final dateError = WeightValidator.validateDate(day, _now);
    if (dateError != null) {
      setState(() => _error = dateError);
      return;
    }
    final repo = ref.read(workoutRepositoryProvider);
    final minutes = int.parse(_duration.text.trim());
    final initial = widget.initial;

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (initial == null) {
        await repo.addWorkout(
          type: _type,
          customLabel: _label.text,
          durationMinutes: minutes,
          startedAt: _startedAt(day),
          notes: _notes.text,
        );
      } else {
        await repo.updateWorkout(
          initial.id,
          type: _type,
          customLabel: _label.text,
          durationMinutes: minutes,
          startedAt: _startedAt(day),
          notes: _notes.text,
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

  Future<void> _delete(Workout w) async {
    final ok = await confirmDestructive(
      context,
      title: 'Delete workout?',
      message:
          '${w.displayName}, ${w.durationMinutes} min on '
          '${formatShortDate(w.startedAt, today: _now)} will be removed.',
      confirmLabel: 'Delete',
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(workoutRepositoryProvider).deleteWorkout(w.id);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not delete. Please try again.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final initial = widget.initial;
    final day = _date ?? dateOnly(_now);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          initial == null ? 'Log workout' : 'Edit workout',
          style: text.titleMedium,
        ),
        const SizedBox(height: AppSpacing.lg),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final t in WorkoutType.values)
              ChoiceChip(
                label: Text(t.label),
                selected: t == _type,
                onSelected: (_) => setState(() => _type = t),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_type == WorkoutType.other) ...[
                TextFormField(
                  controller: _label,
                  maxLength: _maxLabel,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Workout name (optional)',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              TextFormField(
                controller: _duration,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Duration (minutes)',
                ),
                validator: (v) => HealthValidators.workoutMinutes(v ?? ''),
              ),
              const SizedBox(height: AppSpacing.md),
              OutlinedButton.icon(
                onPressed: () => _pickDate(day),
                icon: const Icon(Icons.calendar_today_outlined, size: 18),
                label: Text('On ${relativeDayLabel(day, _now).toLowerCase()}'),
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _notes,
                maxLength: _maxNotes,
                maxLines: 3,
                minLines: 2,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(_error!, style: text.bodySmall?.copyWith(color: p.danger)),
        ],
        const SizedBox(height: AppSpacing.lg),
        FilledButton(
          onPressed: _saving ? null : () => _save(day),
          child: Text(initial == null ? 'Save workout' : 'Save changes'),
        ),
        if (initial != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: p.danger),
            onPressed: _saving ? null : () => _delete(initial),
            child: const Text('Delete workout'),
          ),
      ],
    );
  }
}
