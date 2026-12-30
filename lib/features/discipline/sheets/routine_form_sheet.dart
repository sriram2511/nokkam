import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../data/providers.dart';
import '../../../domain/models/routine.dart';
import '../../shared/sheet_utils.dart';

/// Add a routine, or rename, retype or archive one when [routine] is given.
Future<void> showRoutineFormSheet(BuildContext context, {Routine? routine}) {
  return showFormSheet<void>(
    context,
    builder: (_) => RoutineFormSheet(routine: routine),
  );
}

class RoutineFormSheet extends ConsumerStatefulWidget {
  const RoutineFormSheet({super.key, this.routine});

  final Routine? routine;

  @override
  ConsumerState<RoutineFormSheet> createState() => _RoutineFormSheetState();
}

class _RoutineFormSheetState extends ConsumerState<RoutineFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.routine?.name);
  late RoutineKind _kind = widget.routine?.kind ?? RoutineKind.morning;
  bool _saving = false;
  String? _error;

  bool get _isEditing => widget.routine != null;

  @override
  void dispose() {
    _name.dispose();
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

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final repo = ref.read(routineRepositoryProvider);
    await _run(() async {
      if (_isEditing) {
        await repo.updateRoutine(
          widget.routine!.id,
          name: _name.text,
          kind: _kind,
        );
      } else {
        await repo.addRoutine(name: _name.text, kind: _kind);
      }
    });
  }

  Future<void> _archive() async {
    final ok = await confirmDestructive(
      context,
      title: 'Remove routine?',
      message: 'It will leave your lists. Past completions are kept.',
      confirmLabel: 'Remove',
    );
    if (!ok || !mounted) return;
    await _run(
      () => ref
          .read(routineRepositoryProvider)
          .archiveRoutine(widget.routine!.id),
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
            _isEditing ? 'Edit routine' : 'Add routine',
            style: text.titleMedium,
          ),
          const SizedBox(height: AppSpacing.lg),
          TextFormField(
            controller: _name,
            autofocus: !_isEditing,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 80,
            decoration: const InputDecoration(labelText: 'Name'),
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Enter a routine name' : null,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text('Type', style: text.labelMedium),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              for (final k in RoutineKind.values)
                ChoiceChip(
                  label: Text(k.label),
                  selected: k == _kind,
                  onSelected: (_) => setState(() => _kind = k),
                ),
            ],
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
            child: Text(_isEditing ? 'Save changes' : 'Add routine'),
          ),
          if (_isEditing)
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: context.palette.danger,
              ),
              onPressed: _saving ? null : _archive,
              child: const Text('Remove routine'),
            ),
        ],
      ),
    );
  }
}
