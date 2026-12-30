import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/providers.dart';
import '../../../domain/models/food.dart';
import '../../../domain/models/meal.dart';
import '../../../domain/models/nutrients.dart';
import '../../../domain/services/nutrient_math.dart';
import '../../../domain/services/nutrition_validators.dart';
import '../../shared/sheet_utils.dart';
import '../food_search_page.dart';
import '../providers/nutrition_providers.dart';
import '../widgets/nutrition_common.dart';

/// Opens the meal entry form. Pass [initial] to edit an entry. For a new
/// entry, [mealType] and [day] default to the time of day and the day shown on
/// the Nutrition page.
Future<void> showMealEntrySheet(
  BuildContext context, {
  MealEntry? initial,
  MealType? mealType,
  DateTime? day,
}) {
  return showFormSheet<void>(
    context,
    builder: (_) =>
        MealEntrySheet(initial: initial, mealType: mealType, day: day),
  );
}

enum _Mode { manual, food }

class MealEntrySheet extends ConsumerStatefulWidget {
  const MealEntrySheet({super.key, this.initial, this.mealType, this.day});

  final MealEntry? initial;
  final MealType? mealType;
  final DateTime? day;

  @override
  ConsumerState<MealEntrySheet> createState() => _MealEntrySheetState();
}

class _MealEntrySheetState extends ConsumerState<MealEntrySheet> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _quantity = TextEditingController();
  final _servingUnit = TextEditingController();
  final _nutrients = {
    for (final k in NutrientKind.values) k: TextEditingController(),
  };

  late MealType _type;
  late DateTime _day;
  _Mode _mode = _Mode.manual;

  /// Food-based entries: the food (null once deleted), the stored entry when
  /// editing, and the servings on offer.
  Food? _food;
  MealEntry? _snapshot;
  List<ServingOption> _options = const [];
  ServingOption? _selected;

  bool _saving = false;
  String? _error;

  MealEntry? get _initial => widget.initial;
  DateTime get _now => ref.read(clockProvider)();

  @override
  void initState() {
    super.initState();
    final e = _initial;
    _type = e?.mealType ?? widget.mealType ?? MealType.forTime(_now);
    _day = e != null
        ? e.day
        : dateOnly(widget.day ?? ref.read(selectedNutritionDayProvider));
    if (e == null) return;

    _name.text = e.name;
    if (e.origin == EntryOrigin.manual) {
      if (e.quantity != null) {
        _quantity.text = NutrientMath.formatQuantity(e.quantity!);
      }
      _servingUnit.text = e.servingLabel ?? '';
      for (final k in NutrientKind.values) {
        final v = e.nutrients.valueOf(k);
        if (v != null) _nutrients[k]!.text = trimDecimal(v);
      }
      return;
    }

    // Food-based: scale from the stored values, not from the current food.
    _mode = _Mode.food;
    _snapshot = e;
    if (e.quantity != null) {
      _quantity.text = NutrientMath.formatQuantity(e.quantity!);
    }
    final label = e.servingLabel;
    final amount = e.servingBaseAmount;
    if (label != null && amount != null) {
      _selected = ServingOption(label: label, baseAmount: amount);
      _options = [_selected!];
    }
    final foodId = e.foodId;
    if (foodId != null) {
      ref
          .read(foodRepositoryProvider)
          .getFood(foodId)
          .then((f) {
            if (!mounted || f == null || _snapshot == null) return;
            setState(() {
              _food = f;
              _options = _mergeOptions(_options, NutrientMath.optionsFor(f));
            });
          })
          .catchError((_) {});
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _quantity.dispose();
    _servingUnit.dispose();
    for (final c in _nutrients.values) {
      c.dispose();
    }
    super.dispose();
  }

  static List<ServingOption> _mergeOptions(
    List<ServingOption> a,
    List<ServingOption> b,
  ) {
    final out = [...a];
    for (final o in b) {
      final i = out.indexOf(o);
      if (i < 0) {
        out.add(o);
      } else if (out[i].origin == null && o.origin != null) {
        out[i] = o; // keep the serving's origin for the note below
      }
    }
    return out;
  }

  // ------------------------------------------------------------ food picking

  Future<void> _chooseFood() async {
    final pick = await Navigator.of(
      context,
    ).push<FoodPick>(MaterialPageRoute(builder: (_) => const FoodSearchPage()));
    if (pick == null || !mounted) return;
    final f = pick.food;
    setState(() {
      _error = null;
      if (f == null) {
        _mode = _Mode.manual;
        _food = null;
        _snapshot = null;
        _options = const [];
        _selected = null;
        return;
      }
      _mode = _Mode.food;
      _food = f;
      _snapshot = null;
      _options = NutrientMath.optionsFor(f);
      final def = f.defaultServing;
      _selected = def == null
          ? _options.last
          : _options.firstWhere(
              (o) => o.label == def.label && o.baseAmount == def.baseAmount,
            );
      _quantity.text = _selected!.isBaseUnit ? '100' : '1';
    });
  }

  /// Values for the quantity and serving currently chosen. Null when the
  /// quantity is not a valid number.
  Nutrients? _foodNutrients() {
    final q = NutritionValidators.parse(_quantity.text);
    final sel = _selected;
    if (q == null || q <= 0 || sel == null) return null;
    final snap = _snapshot;
    if (snap != null) {
      return NutrientMath.rescale(
            snap,
            quantity: q,
            servingBaseAmount: sel.baseAmount,
          ) ??
          snap.nutrients;
    }
    final f = _food;
    if (f == null) return null;
    return NutrientMath.forAmount(f.per100, q * sel.baseAmount);
  }

  // ------------------------------------------------------------------ saving

  DateTime _loggedAtForNewEntry() {
    final now = _now;
    return _day == dateOnly(now)
        ? now
        : DateTime(_day.year, _day.month, _day.day, 12);
  }

  MealEntryDraft? _buildDraft() {
    final loggedAt = _initial?.loggedAt ?? _loggedAtForNewEntry();
    if (_mode == _Mode.manual) {
      double? v(NutrientKind k) =>
          NutritionValidators.parseOptional(_nutrients[k]!.text);
      final unit = _servingUnit.text.trim();
      return MealEntryDraft(
        name: _name.text.trim(),
        mealType: _type,
        loggedAt: loggedAt,
        nutrients: Nutrients(
          calories: v(NutrientKind.calories),
          proteinG: v(NutrientKind.protein),
          carbsG: v(NutrientKind.carbs),
          fatG: v(NutrientKind.fat),
          fibreG: v(NutrientKind.fibre),
        ),
        quantity: NutritionValidators.parseOptional(_quantity.text),
        servingLabel: unit.isEmpty ? null : unit,
      );
    }

    final nutrients = _foodNutrients();
    final sel = _selected;
    final q = NutritionValidators.parse(_quantity.text);
    if (nutrients == null || sel == null || q == null) return null;
    final snap = _snapshot;
    if (snap != null) {
      return MealEntryDraft(
        name: snap.name,
        mealType: _type,
        loggedAt: loggedAt,
        nutrients: nutrients,
        foodId: snap.foodId,
        quantity: q,
        servingLabel: sel.label,
        servingBaseAmount: sel.baseAmount,
        origin: snap.origin,
        sourceName: snap.sourceName,
        sourceRef: snap.sourceRef,
      );
    }
    return NutrientMath.draftFromFood(
      food: _food!,
      serving: sel,
      quantity: q,
      mealType: _type,
      loggedAt: loggedAt,
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final draft = _buildDraft();
    if (draft == null) {
      setState(() => _error = 'Choose a food and a quantity.');
      return;
    }
    final repo = ref.read(nutritionRepositoryProvider);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final initial = _initial;
      if (initial == null) {
        await repo.addEntry(draft);
      } else {
        await repo.updateEntry(initial.id, draft);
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

  Future<void> _delete(MealEntry e) async {
    final ok = await confirmDestructive(
      context,
      title: 'Delete entry?',
      message:
          '${e.name} will be removed from ${e.mealType.label.toLowerCase()}.',
      confirmLabel: 'Delete',
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(nutritionRepositoryProvider).deleteEntry(e.id);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not delete. Please try again.');
      }
    }
  }

  // ----------------------------------------------------------------- widgets

  Widget _nutrientField(NutrientKind k) {
    return TextFormField(
      controller: _nutrients[k],
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: k == NutrientKind.calories
            ? 'Calories (kcal)'
            : '${k.label} (g)',
      ),
      validator: (v) => NutritionValidators.entryNutrient(v ?? '', k),
    );
  }

  Widget _manualFields() {
    return Column(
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
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextFormField(
                controller: _quantity,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Quantity (optional)',
                ),
                validator: (v) {
                  final blank = (v ?? '').trim().isEmpty;
                  if (blank && _servingUnit.text.trim().isEmpty) return null;
                  return NutritionValidators.quantity(v ?? '');
                },
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: TextFormField(
                controller: _servingUnit,
                maxLength: NutritionValidators.maxServingLabelLength,
                decoration: const InputDecoration(
                  labelText: 'Serving unit',
                  hintText: 'bowl, piece',
                  counterText: '',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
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
          'Leave a nutrient empty if you do not know it. It is saved as '
          'unknown, not zero.',
          style: Theme.of(context).textTheme.labelMedium,
        ),
      ],
    );
  }

  /// One +/- press changes a serving-based quantity by 1 serving, and a gram
  /// or millilitre quantity by 10.
  double get _quantityStep => (_selected?.isBaseUnit ?? false) ? 10.0 : 1.0;

  /// The quantity after one step in [dir] (1 or -1), or null when that would
  /// leave the range the validator accepts.
  double? _nudged(int dir) {
    final q = NutritionValidators.parse(_quantity.text) ?? 0;
    final next = ((q + dir * _quantityStep) * 100).round() / 100;
    if (next <= 0 || next > 10000) return null;
    return next;
  }

  void _nudge(int dir) {
    final next = _nudged(dir);
    if (next == null) return;
    setState(() => _quantity.text = NutrientMath.formatQuantity(next));
  }

  Widget _quantityStepper() {
    final sel = _selected;
    final unit = sel == null
        ? null
        : sel.isBaseUnit
        ? sel.label
        : 'servings';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconButton(
          tooltip: 'Decrease quantity',
          onPressed: _saving || _nudged(-1) == null ? null : () => _nudge(-1),
          icon: const Icon(Icons.remove),
        ),
        Expanded(
          child: TextFormField(
            controller: _quantity,
            textAlign: TextAlign.center,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Quantity',
              suffixText: unit,
            ),
            validator: (v) => NutritionValidators.quantity(v ?? ''),
          ),
        ),
        IconButton(
          tooltip: 'Increase quantity',
          onPressed: _saving || _nudged(1) == null ? null : () => _nudge(1),
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }

  /// "For 1.5 × idli · 58 g", or "For 150 g" for a gram or millilitre amount.
  String _portionLabel(ServingOption sel, double quantity, String unit) {
    final portion = NutrientMath.describePortion(quantity, sel.label);
    if (sel.isBaseUnit) return 'For $portion';
    return 'For $portion · ${trimDecimal(quantity * sel.baseAmount)} $unit';
  }

  Widget _foodFields() {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final snap = _snapshot;
    final food = _food;
    final name = snap?.name ?? food?.name ?? '';
    final sourceLabel = snap?.sourceLabel ?? food?.sourceLabel;
    final isDataset = snap != null
        ? snap.origin == EntryOrigin.dataset
        : (food != null && !food.isCustom);
    final ref0 = snap?.sourceRef ?? food?.sourceRef;
    final basisUnit = food?.basis.unit ?? 'g';
    final nutrients = _foodNutrients();
    final sel = _selected;
    final quantity = NutritionValidators.parse(_quantity.text);
    final derived =
        _selected != null &&
        _options.any(
          (o) => o == _selected && o.origin == ServingOrigin.derived,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            border: Border.all(color: p.border),
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: text.titleMedium),
                    if (sourceLabel != null || ref0 != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          [
                            if (sourceLabel != null) 'Source: $sourceLabel',
                            if (ref0 != null) 'code $ref0',
                          ].join(' · '),
                          style: text.labelMedium,
                        ),
                      ),
                  ],
                ),
              ),
              if (sourceLabel != null)
                SourceChip(label: sourceLabel, highlight: isDataset),
              TextButton(
                onPressed: _saving ? null : _chooseFood,
                child: const Text('Change'),
              ),
            ],
          ),
        ),
        if (snap != null && food == null && snap.foodId != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Text(
              'This food was removed. The values saved with this entry are '
              'kept.',
              style: text.labelMedium,
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        LayoutBuilder(
          builder: (context, constraints) {
            final serving = DropdownButtonFormField<ServingOption>(
              key: ValueKey(_selected),
              initialValue: _selected,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Serving'),
              items: [
                for (final o in _options)
                  DropdownMenuItem(
                    value: o,
                    child: Text(
                      o.isBaseUnit && o.baseAmount == 1
                          ? (o.label == 'ml' ? 'Millilitres (ml)' : 'Grams (g)')
                          : servingText(
                              o.label,
                              o.baseAmount,
                              FoodBasis.fromUnit(basisUnit),
                              derived: o.origin == ServingOrigin.derived,
                            ),
                    ),
                  ),
              ],
              onChanged: (o) => setState(() => _selected = o),
              validator: (o) => o == null ? 'Choose a serving' : null,
            );
            final stepper = _quantityStepper();
            // Side by side only when both controls keep usable widths. Phones
            // stack them, so a serving name is never cut short.
            if (constraints.maxWidth < 420) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  serving,
                  const SizedBox(height: AppSpacing.md),
                  stepper,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 5, child: stepper),
                const SizedBox(width: AppSpacing.md),
                Expanded(flex: 4, child: serving),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.lg),
        if (nutrients == null || sel == null || quantity == null)
          Text('Enter a quantity.', style: text.bodyMedium)
        else
          NutritionPanel(
            nutrients: nutrients,
            forLabel: _portionLabel(sel, quantity, basisUnit),
          ),
        if (food != null) ...[
          const SizedBox(height: AppSpacing.md),
          Per100Reference(unit: food.basis.unit, nutrients: food.per100),
        ],
        if (derived)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Text(
              '≈ means the serving weight was calculated from the dataset\'s '
              'per-serving values, not stated by it.',
              style: text.labelMedium,
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final initial = _initial;
    final types = [
      ...MealType.loggable,
      if (_type == MealType.other) MealType.other,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          initial == null ? 'Log meal' : 'Edit entry',
          style: text.titleMedium,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(relativeDayLabel(_day, _now), style: text.bodySmall),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final t in types)
              ChoiceChip(
                label: Text(t.label),
                selected: t == _type,
                onSelected: (_) => setState(() => _type = t),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        if (initial == null && _mode == _Mode.manual) ...[
          OutlinedButton.icon(
            onPressed: _saving ? null : _chooseFood,
            icon: const Icon(Icons.search, size: 18),
            label: const Text('Search foods'),
          ),
          const SizedBox(height: AppSpacing.md),
          Text('Or enter the values yourself', style: text.bodySmall),
          const SizedBox(height: AppSpacing.sm),
        ],
        Form(
          key: _formKey,
          child: _mode == _Mode.manual ? _manualFields() : _foodFields(),
        ),
        if (_error != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(_error!, style: text.bodySmall?.copyWith(color: p.danger)),
        ],
        const SizedBox(height: AppSpacing.lg),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(initial == null ? 'Save meal' : 'Save changes'),
        ),
        if (initial != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: p.danger),
            onPressed: _saving ? null : () => _delete(initial),
            child: const Text('Delete entry'),
          ),
      ],
    );
  }
}
