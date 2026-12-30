import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/providers.dart';
import '../../../domain/models/meal.dart';
import '../../../domain/models/nutrients.dart';
import '../../../domain/services/nutrition_validators.dart';
import '../../shared/sheet_utils.dart';

Future<void> showTargetsSheet(BuildContext context) {
  return showFormSheet<void>(context, builder: (_) => const TargetsSheet());
}

/// Daily calorie, macro and fibre targets, in grams. A blank field means no
/// target. Changes apply from today; earlier days keep their targets.
class TargetsSheet extends ConsumerStatefulWidget {
  const TargetsSheet({super.key});

  @override
  ConsumerState<TargetsSheet> createState() => _TargetsSheetState();
}

class _TargetsSheetState extends ConsumerState<TargetsSheet> {
  final _formKey = GlobalKey<FormState>();
  final _controllers = {
    for (final k in NutrientKind.values) k: TextEditingController(),
  };
  bool _saving = false;
  String? _error;

  DateTime get _today => dateOnly(ref.read(clockProvider)());

  @override
  void initState() {
    super.initState();
    ref
        .read(nutritionRepositoryProvider)
        .watchTargets(_today)
        .first
        .then((t) {
          if (!mounted) return;
          // Do not overwrite anything typed while this was loading.
          if (_controllers.values.any((c) => c.text.isNotEmpty)) return;
          for (final k in NutrientKind.values) {
            final v = t.valueOf(k);
            if (v != null) _controllers[k]!.text = trimDecimal(v);
          }
        })
        .catchError((_) {});
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    double? v(NutrientKind k) =>
        NutritionValidators.parseOptional(_controllers[k]!.text);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(nutritionRepositoryProvider)
          .saveTargets(
            NutritionTargetValues(
              calories: v(NutrientKind.calories),
              proteinG: v(NutrientKind.protein),
              carbsG: v(NutrientKind.carbs),
              fatG: v(NutrientKind.fat),
              fibreG: v(NutrientKind.fibre),
            ),
            effectiveFrom: _today,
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

  Widget _field(NutrientKind kind) {
    final isCalories = kind == NutrientKind.calories;
    return TextFormField(
      controller: _controllers[kind],
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: isCalories ? 'Calories (kcal)' : '${kind.label} (g)',
        hintText: 'No target',
      ),
      validator: (v) => NutritionValidators.target(v ?? '', kind),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Daily targets', style: text.titleMedium),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Leave a field empty for no target. Changes apply from today. '
          'Earlier days keep the targets they had.',
          style: text.bodySmall,
        ),
        const SizedBox(height: AppSpacing.lg),
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _field(NutrientKind.calories),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(child: _field(NutrientKind.protein)),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: _field(NutrientKind.carbs)),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(child: _field(NutrientKind.fat)),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: _field(NutrientKind.fibre)),
                ],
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
          child: const Text('Save targets'),
        ),
      ],
    );
  }
}
