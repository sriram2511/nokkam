import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import '../../domain/models/food.dart';
import '../dashboard/widgets/dashboard_primitives.dart';
import 'food_library_page.dart';
import 'providers/nutrition_providers.dart';
import 'sheets/food_form_sheet.dart';
import 'widgets/nutrition_common.dart';

/// What the user chose on the search page.
class FoodPick {
  const FoodPick.food(Food this.food);
  const FoodPick.manual() : food = null;

  /// Null means "enter the values manually".
  final Food? food;
}

/// Search foods, pick a recent one, create a custom food, or choose manual
/// entry. Pops with a [FoodPick].
class FoodSearchPage extends ConsumerStatefulWidget {
  const FoodSearchPage({super.key});

  @override
  ConsumerState<FoodSearchPage> createState() => _FoodSearchPageState();
}

class _FoodSearchPageState extends ConsumerState<FoodSearchPage> {
  final _controller = TextEditingController();
  Timer? _debounce;
  String _query = '';
  FoodDiet? _diet;
  String? _category;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), () {
      if (mounted) setState(() => _query = value.trim());
    });
  }

  void _pick(Food f) => Navigator.of(context).pop(FoodPick.food(f));

  Future<void> _createCustom() async {
    final food = await showFoodFormSheet(context);
    if (food != null && mounted) _pick(food);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // Watching starts the bundled dataset load the first time search opens.
    ref.watch(bundledFoodStatusProvider);
    final filtering = _diet != null || _category != null;
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: _onChanged,
          decoration: const InputDecoration(
            hintText: 'Search foods',
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
          ),
        ),
        shape: Border(bottom: BorderSide(color: p.border)),
      ),
      body: Column(
        children: [
          _FoodFilters(
            diet: _diet,
            category: _category,
            onDiet: (d) => setState(() => _diet = d),
            onCategory: (c) => setState(() => _category = c),
          ),
          Expanded(
            child: _query.isEmpty && !filtering
                ? _Suggestions(onPick: _pick)
                : _Results(
                    query: _query,
                    diet: _diet,
                    category: _category,
                    onPick: _pick,
                  ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _createCustom,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Custom food'),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () =>
                      Navigator.of(context).pop(const FoodPick.manual()),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Enter manually'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Suggestions extends ConsumerWidget {
  const _Suggestions({required this.onPick});

  final ValueChanged<Food> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recent = ref.watch(recentFoodsProvider);
    final datasets = ref.watch(foodDatasetsProvider);
    final custom = ref.watch(customFoodsProvider);
    final text = Theme.of(context).textTheme;

    final noFoodsAtAll =
        (datasets.value?.isEmpty ?? false) && (custom.value?.isEmpty ?? false);

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        if (noFoodsAtAll)
          DashboardCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('No foods yet', style: text.titleSmall),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'No foods are stored on this device. Add a custom food, '
                  'or import a food data file in the Food library.',
                  style: text.bodySmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                TextButton(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(builder: (_) => const FoodLibraryPage()),
                  ),
                  child: const Text('Open Food library'),
                ),
              ],
            ),
          ),
        if (recent.value?.isNotEmpty ?? false) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Text('Recent', style: text.titleSmall),
          ),
          for (final f in recent.requireValue)
            FoodTile(food: f, onTap: () => onPick(f)),
        ] else if (!noFoodsAtAll)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: Text(
              'Type a food name to search.',
              style: text.bodyMedium?.copyWith(
                color: context.palette.textSecondary,
              ),
            ),
          ),
      ],
    );
  }
}

class _Results extends ConsumerWidget {
  const _Results({
    required this.query,
    required this.onPick,
    this.diet,
    this.category,
  });

  final String query;
  final FoodDiet? diet;
  final String? category;
  final ValueChanged<Food> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final search = (text: query, category: category, diet: diet);
    final results = ref.watch(foodSearchProvider(search));
    final text = Theme.of(context).textTheme;
    if (results.hasError) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: InlineError(
          message: "Couldn't search foods.",
          onRetry: () => ref.invalidate(foodSearchProvider(search)),
        ),
      );
    }
    if (!results.hasValue) return const SectionLoading(height: 120);
    final foods = results.requireValue;
    if (foods.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Text(
          query.isEmpty
              ? 'No foods match this filter.'
              : 'No foods match "$query". Add it as a custom food, or enter '
                    'the values manually.',
          style: text.bodyMedium?.copyWith(
            color: context.palette.textSecondary,
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(AppSpacing.lg),
      itemCount: foods.length,
      itemBuilder: (_, i) =>
          FoodTile(food: foods[i], onTap: () => onPick(foods[i])),
    );
  }
}

/// Diet and category chips above the results. Tapping a selected chip clears it.
class _FoodFilters extends ConsumerWidget {
  const _FoodFilters({
    required this.diet,
    required this.category,
    required this.onDiet,
    required this.onCategory,
  });

  final FoodDiet? diet;
  final String? category;
  final ValueChanged<FoodDiet?> onDiet;
  final ValueChanged<String?> onCategory;

  static String _title(String raw) {
    final words = raw.replaceAll('_', ' ');
    return words.isEmpty ? words : words[0].toUpperCase() + words.substring(1);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = ref.watch(foodCategoriesProvider).value ?? const [];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        children: [
          for (final d in FoodDiet.values)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: ChoiceChip(
                label: Text(d.label),
                selected: diet == d,
                onSelected: (on) => onDiet(on ? d : null),
              ),
            ),
          for (final c in categories)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: ChoiceChip(
                label: Text(_title(c)),
                selected: category == c,
                onSelected: (on) => onCategory(on ? c : null),
              ),
            ),
        ],
      ),
    );
  }
}

/// A food in a list: name, values per 100, servings and source.
class FoodTile extends StatelessWidget {
  const FoodTile({super.key, required this.food, this.onTap});

  final Food food;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final f = food;
    final servings = [
      for (final s in f.servings.take(3))
        servingText(
          s.label,
          s.baseAmount,
          f.basis,
          derived: s.origin == ServingOrigin.derived,
        ),
    ];
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(f.name, style: text.bodyLarge),
                  if (f.localName != null)
                    Text(f.localName!, style: text.bodySmall),
                  const SizedBox(height: 2),
                  Text(
                    'Per 100 ${f.basis.unit}: ${nutrientSummary(f.per100)}',
                    style: text.bodySmall,
                  ),
                  if (!f.isCustom)
                    Text(
                      'Estimate, not lab-verified',
                      style: text.labelSmall?.copyWith(color: p.textSecondary),
                    ),
                  Text(
                    servings.isEmpty
                        ? 'No serving sizes. Enter ${f.basis.unit}.'
                        : servings.join(' · '),
                    style: text.bodySmall?.copyWith(color: p.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            SourceChip(label: f.sourceLabel, highlight: !f.isCustom),
          ],
        ),
      ),
    );
  }
}
