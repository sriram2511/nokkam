import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/providers.dart';
import '../../../domain/models/food.dart';
import '../../../domain/models/nutrients.dart';
import '../../../domain/services/nutrient_math.dart';
import '../../../domain/services/nutrition_validators.dart';
import '../../shared/sheet_utils.dart';

/// Opens the custom food form. Pass [initial] to edit a custom food. Returns
/// the saved food, or null when cancelled or deleted.
Future<Food?> showFoodFormSheet(BuildContext context, {Food? initial}) {
  return showFormSheet<Food>(
    context,
    builder: (_) => FoodFormSheet(initial: initial),
  );
}

class _ServingFields {
  _ServingFields({String label = '', String amount = ''})
    : label = TextEditingController(text: label),
      amount = TextEditingController(text: amount);

  final TextEditingController label;
  final TextEditingController amount;

  bool get isBlank => label.text.trim().isEmpty && amount.text.trim().isEmpty;

  void dispose() {
    label.dispose();
    amount.dispose();
  }
}

/// Create or edit a food you entered yourself. Values are stored per 100 g or
/// 100 ml. When you only know the values for one serving, choose "Per
/// serving" and give that serving's size: the values are converted, nothing
/// is guessed.
class FoodFormSheet extends ConsumerStatefulWidget {
  const FoodFormSheet({super.key, this.initial});

  final Food? initial;

  @override
  ConsumerState<FoodFormSheet> createState() => _FoodFormSheetState();
}

class _FoodFormSheetState extends ConsumerState<FoodFormSheet> {
  static const _maxServings = 6;

  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _localName = TextEditingController();
  final _nutrients = {
    for (final k in NutrientKind.values) k: TextEditingController(),
  };
  final _servings = <_ServingFields>[];

  FoodBasis _basis = FoodBasis.gram;
  bool _perServing = false;
  bool _saving = false;
  String? _error;

  bool get _editing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final f = widget.initial;
    if (f != null) {
      _name.text = f.name;
      _localName.text = f.localName ?? '';
      _basis = f.basis;
      for (final k in NutrientKind.values) {
        final v = f.per100.valueOf(k);
        if (v != null) _nutrients[k]!.text = trimDecimal(v);
      }
      for (final s in f.servings) {
        _servings.add(
          _ServingFields(
            label: s.label,
            amount: NutrientMath.formatQuantity(s.baseAmount),
          ),
        );
      }
    }
    if (_servings.isEmpty) _servings.add(_ServingFields());
  }

  @override
  void dispose() {
    _name.dispose();
    _localName.dispose();
    for (final c in _nutrients.values) {
      c.dispose();
    }
    for (final s in _servings) {
      s.dispose();
    }
    super.dispose();
  }

  double? _value(NutrientKind k) =>
      NutritionValidators.parseOptional(_nutrients[k]!.text);

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final servings = <ServingDraft>[];
    final labels = <String>{};
    for (final s in _servings) {
      if (s.isBlank) continue;
      final label = s.label.text.trim();
      if (!labels.add(label.toLowerCase())) {
        setState(() => _error = 'Serving names must be different.');
        return;
      }
      servings.add(
        ServingDraft(
          label: label,
          baseAmount: NutritionValidators.parse(s.amount.text)!,
          isDefault: servings.isEmpty,
        ),
      );
    }

    var per100 = Nutrients(
      calories: _value(NutrientKind.calories),
      proteinG: _value(NutrientKind.protein),
      carbsG: _value(NutrientKind.carbs),
      fatG: _value(NutrientKind.fat),
      fibreG: _value(NutrientKind.fibre),
    );
    if (_perServing) {
      // Validated: the first serving exists and has a size.
      per100 = NutrientMath.per100FromServing(
        per100,
        servings.first.baseAmount,
      );
      final tooHigh = NutrientKind.values.any(
        (k) => (per100.valueOf(k) ?? 0) > NutritionValidators.per100Max(k),
      );
      if (tooHigh) {
        setState(
          () => _error =
              'These values are too high for the serving size. '
              'Check the numbers and the serving size.',
        );
        return;
      }
    }

    final draft = FoodDraft(
      name: _name.text.trim(),
      localName: _localName.text.trim(),
      basis: _basis,
      per100: per100,
      servings: servings,
    );

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final repo = ref.read(foodRepositoryProvider);
      final int id;
      if (_editing) {
        id = widget.initial!.id;
        await repo.updateCustomFood(id, draft);
      } else {
        id = await repo.addCustomFood(draft);
      }
      final saved = await repo.getFood(id);
      if (mounted) Navigator.of(context).pop(saved);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save. Please try again.';
        });
      }
    }
  }

  Future<void> _delete() async {
    final food = widget.initial!;
    final ok = await confirmDestructive(
      context,
      title: 'Delete food?',
      message:
          '"${food.name}" will be removed from your foods. Meals you already '
          'logged keep their values.',
      confirmLabel: 'Delete',
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(foodRepositoryProvider).deleteFood(food.id);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not delete. Please try again.');
      }
    }
  }

  Widget _nutrientField(NutrientKind k) {
    final isCalories = k == NutrientKind.calories;
    return TextFormField(
      controller: _nutrients[k],
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: isCalories ? 'Calories (kcal)' : '${k.label} (g)',
      ),
      validator: (v) => NutritionValidators.foodNutrient(
        v ?? '',
        k,
        requiredValue: isCalories,
        perServing: _perServing,
      ),
    );
  }

  Widget _servingRow(int index) {
    final s = _servings[index];
    final required = _perServing && index == 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: TextFormField(
              controller: s.label,
              textCapitalization: TextCapitalization.none,
              decoration: InputDecoration(
                labelText: required
                    ? 'Serving name'
                    : 'Serving name (optional)',
                hintText: 'idli, katori, cup',
              ),
              validator: (v) {
                final amountFilled = s.amount.text.trim().isNotEmpty;
                if (!required && !amountFilled && (v ?? '').trim().isEmpty) {
                  return null;
                }
                return NutritionValidators.servingLabel(v ?? '');
              },
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            flex: 2,
            child: TextFormField(
              controller: s.amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(labelText: 'Size (${_basis.unit})'),
              validator: (v) {
                final labelFilled = s.label.text.trim().isNotEmpty;
                if (!required && !labelFilled && (v ?? '').trim().isEmpty) {
                  return null;
                }
                return NutritionValidators.servingAmount(v ?? '');
              },
            ),
          ),
          if (_servings.length > 1 && !required)
            IconButton(
              tooltip: 'Remove serving',
              icon: const Icon(Icons.close, size: 18),
              onPressed: () => setState(() {
                _servings.removeAt(index).dispose();
              }),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final unit = _basis.unit;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(_editing ? 'Edit food' : 'Custom food', style: text.titleMedium),
        const SizedBox(height: AppSpacing.lg),
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.sentences,
                maxLength: NutritionValidators.maxNameLength,
                decoration: const InputDecoration(
                  labelText: 'Food name',
                  counterText: '',
                ),
                validator: (v) => NutritionValidators.name(v ?? ''),
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _localName,
                maxLength: NutritionValidators.maxNameLength,
                decoration: const InputDecoration(
                  labelText: 'Other name (optional)',
                  counterText: '',
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  for (final b in FoodBasis.values)
                    ChoiceChip(
                      label: Text(
                        b == FoodBasis.gram ? 'Solid (g)' : 'Liquid (ml)',
                      ),
                      selected: _basis == b,
                      onSelected: (_) => setState(() => _basis = b),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              if (!_editing) ...[
                Text('The values below are for', style: text.bodySmall),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.sm,
                  children: [
                    ChoiceChip(
                      label: Text('100 $unit'),
                      selected: !_perServing,
                      onSelected: (_) => setState(() => _perServing = false),
                    ),
                    ChoiceChip(
                      label: const Text('One serving'),
                      selected: _perServing,
                      onSelected: (_) => setState(() => _perServing = true),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
              ] else ...[
                Text('Values per 100 $unit', style: text.bodySmall),
                const SizedBox(height: AppSpacing.xs),
              ],
              _nutrientField(NutrientKind.calories),
              const SizedBox(height: AppSpacing.md),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _nutrientField(NutrientKind.protein)),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: _nutrientField(NutrientKind.carbs)),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _nutrientField(NutrientKind.fat)),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: _nutrientField(NutrientKind.fibre)),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Leave a nutrient empty if you do not know it. It is stored '
                'as unknown, not zero.',
                style: text.labelMedium,
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                _perServing
                    ? 'Serving the values are for'
                    : 'Servings (optional)',
                style: text.titleSmall,
              ),
              const SizedBox(height: AppSpacing.sm),
              for (var i = 0; i < _servings.length; i++) _servingRow(i),
              if (_servings.length < _maxServings)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () =>
                        setState(() => _servings.add(_ServingFields())),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add serving'),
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
          onPressed: _saving ? null : _save,
          child: Text(_editing ? 'Save changes' : 'Save food'),
        ),
        if (_editing)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: p.danger),
            onPressed: _saving ? null : _delete,
            child: const Text('Delete food'),
          ),
      ],
    );
  }
}
