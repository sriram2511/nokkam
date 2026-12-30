import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../data/providers.dart';
import '../../../domain/models/book.dart';
import '../../../domain/services/reading_rules.dart';
import '../../shared/sheet_utils.dart';

Future<void> showGoalsSheet(BuildContext context, ReadingGoals current) {
  return showFormSheet<void>(
    context,
    builder: (_) => GoalsSheet(current: current),
  );
}

/// Daily and weekly page targets. A blank field means no goal.
class GoalsSheet extends ConsumerStatefulWidget {
  const GoalsSheet({super.key, required this.current});

  final ReadingGoals current;

  @override
  ConsumerState<GoalsSheet> createState() => _GoalsSheetState();
}

class _GoalsSheetState extends ConsumerState<GoalsSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _daily = TextEditingController(
    text: widget.current.dailyPages?.toString(),
  );
  late final _weekly = TextEditingController(
    text: widget.current.weeklyPages?.toString(),
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _daily.dispose();
    _weekly.dispose();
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
          .read(readingGoalRepositoryProvider)
          .saveGoals(
            ReadingGoals(
              dailyPages: ReadingValidators.parseWhole(_daily.text),
              weeklyPages: ReadingValidators.parseWhole(_weekly.text),
            ),
          );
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
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Reading goals', style: text.titleMedium),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Targets are in pages. Leave a field empty for no goal. Weeks start '
          'on Monday.',
          style: text.bodySmall,
        ),
        const SizedBox(height: AppSpacing.lg),
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _daily,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Pages per day',
                  hintText: 'No goal',
                ),
                validator: (v) => ReadingValidators.goal(v ?? ''),
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _weekly,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Pages per week',
                  hintText: 'No goal',
                ),
                validator: (v) => ReadingValidators.goal(v ?? ''),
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
          onPressed: _saving ? null : _save,
          child: const Text('Save goals'),
        ),
      ],
    );
  }
}
