import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/providers.dart';
import '../../../domain/models/book.dart';
import '../../../domain/models/meal.dart';
import '../../../domain/models/nutrients.dart';
import '../../../domain/models/usage_history.dart';
import '../../../domain/services/nutrition_validators.dart';
import '../../../domain/services/reading_rules.dart';
import '../../../domain/services/settings_validators.dart';
import '../../dashboard/providers/dashboard_providers.dart';
import '../widgets/settings_widgets.dart';

/// Daily targets. Calorie and fibre targets are the same ones the Nutrition
/// page edits, and reading and screen-time goals are the same ones Learning
/// and Digital Wellbeing edit. Each value is stored once, in its existing
/// repository, and this page only reads and writes through those repositories.
///
/// Calorie and fibre changes apply from today, as on the Nutrition page.
/// Leave a field empty for no target.
class GoalsPage extends ConsumerStatefulWidget {
  const GoalsPage({super.key});

  @override
  ConsumerState<GoalsPage> createState() => _GoalsPageState();
}

class _GoalsPageState extends ConsumerState<GoalsPage> {
  final _formKey = GlobalKey<FormState>();
  final _calories = TextEditingController();
  final _fibre = TextEditingController();
  final _steps = TextEditingController();
  final _pages = TextEditingController();
  final _screen = TextEditingController();

  /// Values as loaded, so only changed targets are written.
  final Map<String, String> _loaded = {};
  bool _ready = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final today = dateOnly(ref.read(clockProvider)());
      final targets = await ref
          .read(nutritionRepositoryProvider)
          .watchTargets(today)
          .first;
      final steps = await ref
          .read(settingsRepositoryProvider)
          .watchStepsTarget()
          .first;
      final reading = await ref
          .read(readingGoalRepositoryProvider)
          .watchGoals()
          .first;
      final screen =
          (await ref.read(usageHistoryRepositoryProvider).watchGoals().first)
              .where((g) => g.isTotal)
              .firstOrNull;
      if (!mounted) return;
      _set(_calories, 'calories', targets.calories, trimDecimal);
      _set(_fibre, 'fibre', targets.fibreG, trimDecimal);
      _set(_steps, 'steps', steps?.toDouble(), (v) => '${v.round()}');
      _set(
        _pages,
        'pages',
        reading.dailyPages?.toDouble(),
        (v) => '${v.round()}',
      );
      _set(
        _screen,
        'screen',
        screen?.target.inMinutes.toDouble(),
        (v) => '${v.round()}',
      );
      setState(() => _ready = true);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not load your goals. Go back and retry.',
        );
      }
    }
  }

  void _set(
    TextEditingController c,
    String key,
    double? value,
    String Function(double) fmt,
  ) {
    final text = value == null ? '' : fmt(value);
    c.text = text;
    _loaded[key] = text;
  }

  @override
  void dispose() {
    for (final c in [_calories, _fibre, _steps, _pages, _screen]) {
      c.dispose();
    }
    super.dispose();
  }

  bool _changed(String key, TextEditingController c) =>
      (_loaded[key] ?? '') != c.text.trim();

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final today = ref.read(todayProvider);

      if (_changed('calories', _calories) || _changed('fibre', _fibre)) {
        // Keep the macro targets as they are. Only calories and fibre change.
        final repo = ref.read(nutritionRepositoryProvider);
        final current = await repo.watchTargets(today).first;
        await repo.saveTargets(
          NutritionTargetValues(
            calories: NutritionValidators.parseOptional(_calories.text),
            proteinG: current.proteinG,
            carbsG: current.carbsG,
            fatG: current.fatG,
            fibreG: NutritionValidators.parseOptional(_fibre.text),
          ),
          effectiveFrom: today,
        );
      }

      if (_changed('steps', _steps)) {
        await ref
            .read(settingsRepositoryProvider)
            .setStepsTarget(SettingsValidators.parseWhole(_steps.text));
      }

      if (_changed('pages', _pages)) {
        final repo = ref.read(readingGoalRepositoryProvider);
        final current = await repo.watchGoals().first;
        await repo.saveGoals(
          ReadingGoals(
            dailyPages: ReadingValidators.parseWhole(_pages.text),
            weeklyPages: current.weeklyPages,
          ),
        );
      }

      if (_changed('screen', _screen)) {
        final repo = ref.read(usageHistoryRepositoryProvider);
        final minutes = SettingsValidators.parseWhole(_screen.text);
        if (minutes == null) {
          await repo.deleteGoal(UsageGoal.totalKey);
        } else {
          await repo.saveGoal(UsageGoal(target: Duration(minutes: minutes)));
        }
      }

      if (!mounted) return;
      _loaded
        ..['calories'] = _calories.text.trim()
        ..['fibre'] = _fibre.text.trim()
        ..['steps'] = _steps.text.trim()
        ..['pages'] = _pages.text.trim()
        ..['screen'] = _screen.text.trim();
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Goals saved.')));
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Some goals could not be saved. Check them and try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;

    return Scaffold(
      appBar: AppBar(title: const Text('Goals')),
      body: !_ready && _error == null
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  const SettingsLabel('DAILY TARGETS'),
                  Text(
                    'Leave a field empty for no target. Calorie and fibre '
                    'changes apply from today. Earlier days keep their targets.',
                    style: text.bodySmall?.copyWith(color: p.textSecondary),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  _field(
                    _calories,
                    'Calories (kcal)',
                    (v) => NutritionValidators.target(
                      v ?? '',
                      NutrientKind.calories,
                    ),
                  ),
                  _field(
                    _fibre,
                    'Fibre (g)',
                    (v) =>
                        NutritionValidators.target(v ?? '', NutrientKind.fibre),
                  ),
                  _field(
                    _steps,
                    'Steps',
                    (v) => SettingsValidators.stepsTarget(v ?? ''),
                  ),
                  _field(
                    _pages,
                    'Reading (pages a day)',
                    (v) => ReadingValidators.goal(v ?? ''),
                  ),
                  _field(
                    _screen,
                    'Screen time (minutes a day, total)',
                    (v) => SettingsValidators.screenTimeMinutes(v ?? ''),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.sm),
                      child: Text(
                        _error!,
                        style: text.bodySmall?.copyWith(color: p.danger),
                      ),
                    ),
                  const SizedBox(height: AppSpacing.lg),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Text(_saving ? 'Saving...' : 'Save goals'),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _field(
    TextEditingController c,
    String label,
    String? Function(String?) validator,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: TextFormField(
        controller: c,
        enabled: !_saving,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label, hintText: 'No target'),
        validator: validator,
      ),
    );
  }
}
