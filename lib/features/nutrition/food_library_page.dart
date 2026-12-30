import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/date_utils.dart';
import '../../data/providers.dart';
import '../../domain/models/food.dart';
import '../dashboard/widgets/dashboard_primitives.dart';
import '../health/widgets/health_common.dart';
import '../shared/sheet_utils.dart';
import 'food_import_page.dart';
import 'food_search_page.dart';
import 'providers/nutrition_providers.dart';
import 'sheets/food_form_sheet.dart';

/// Your custom foods and the datasets you imported.
class FoodLibraryPage extends ConsumerWidget {
  const FoodLibraryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final custom = ref.watch(customFoodsProvider);
    final datasets = ref.watch(foodDatasetsProvider);
    final now = ref.watch(clockProvider)();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Food library'),
        shape: Border(bottom: BorderSide(color: p.border)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.xxl,
        ),
        children: [
          HealthCard(
            title: 'Custom foods',
            actionLabel: 'Add',
            onAction: () => showFoodFormSheet(context),
            child: AsyncSection<List<Food>>(
              value: custom,
              onRetry: () => ref.invalidate(customFoodsProvider),
              builder: (foods) {
                if (foods.isEmpty) {
                  return Text(
                    'Foods you create appear here and in search.',
                    style: text.bodyMedium?.copyWith(color: p.textSecondary),
                  );
                }
                return Column(
                  children: [
                    for (final f in foods)
                      FoodTile(
                        food: f,
                        onTap: () => showFoodFormSheet(context, initial: f),
                      ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          HealthCard(
            title: 'Imported datasets',
            child: AsyncSection<List<FoodDataset>>(
              value: datasets,
              onRetry: () => ref.invalidate(foodDatasetsProvider),
              builder: (list) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (list.isEmpty)
                    Text(
                      'No datasets imported. NOKKAM does not include food '
                      'data. Import a CSV or JSON file that you have the '
                      'right to use.',
                      style: text.bodyMedium?.copyWith(color: p.textSecondary),
                    ),
                  for (final d in list)
                    _DatasetTile(
                      dataset: d,
                      now: now,
                      onTap: () => showFormSheet<void>(
                        context,
                        builder: (_) => _DatasetSheet(dataset: d, now: now),
                      ),
                    ),
                  const SizedBox(height: AppSpacing.sm),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(builder: (_) => const FoodImportPage()),
                    ),
                    icon: const Icon(Icons.upload_file_outlined, size: 18),
                    label: const Text('Import food file'),
                  ),
                  TextButton(
                    onPressed: () => showFoodFileFormatHelp(context),
                    child: const Text('File format'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DatasetTile extends StatelessWidget {
  const _DatasetTile({
    required this.dataset,
    required this.now,
    required this.onTap,
  });

  final FoodDataset dataset;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final i = dataset.info;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    i.version == null ? i.name : '${i.name} ${i.version}',
                    style: text.bodyLarge,
                  ),
                  Text(
                    '${dataset.foodCount} foods · Licence: '
                    '${i.licence ?? 'not entered'}',
                    style: text.bodySmall?.copyWith(color: p.textSecondary),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: p.textSecondary),
          ],
        ),
      ),
    );
  }
}

class _DatasetSheet extends ConsumerWidget {
  const _DatasetSheet({required this.dataset, required this.now});

  final FoodDataset dataset;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final i = dataset.info;

    Widget row(String label, String? value) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 96, child: Text(label, style: text.bodySmall)),
          Expanded(
            child: SelectableText(
              value ?? 'Not entered',
              style: text.bodyMedium,
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(i.name, style: text.titleMedium),
        const SizedBox(height: AppSpacing.md),
        row('Version', i.version),
        row('Publisher', i.publisher),
        row('Licence', i.licence),
        row('Link', i.url),
        row('Foods', '${dataset.foodCount}'),
        row('Imported', formatShortDate(dataset.importedAt, today: now)),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'These details are what you entered when importing. NOKKAM does '
          'not check them.',
          style: text.labelMedium,
        ),
        const SizedBox(height: AppSpacing.md),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: p.danger),
          onPressed: () async {
            final ok = await confirmDestructive(
              context,
              title: 'Delete dataset?',
              message:
                  'The ${dataset.foodCount} foods in "${i.name}" will be '
                  'removed. Meals you already logged keep their values.',
              confirmLabel: 'Delete',
            );
            if (!ok || !context.mounted) return;
            await runGuarded(
              context,
              () => ref.read(foodRepositoryProvider).deleteDataset(dataset.id),
            );
            if (context.mounted) Navigator.of(context).pop();
          },
          child: const Text('Delete dataset'),
        ),
      ],
    );
  }
}

/// Explains the CSV and JSON layouts the importer accepts.
Future<void> showFoodFileFormatHelp(BuildContext context) {
  final text = Theme.of(context).textTheme;
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Food file format', style: text.titleMedium),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'CSV: one food per row, with a header row.',
              style: text.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Required: name, calories_per_100 (kcal)\n'
              'Optional: protein_per_100, carbs_per_100, fat_per_100, '
              'fibre_per_100 (grams), basis (g or ml), source_ref (the '
              "food's code), local_name, category, serving_label, "
              'serving_amount (grams or ml in one serving)',
              style: text.bodySmall,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'A blank cell, NA or Tr is saved as unknown, never as zero. A '
              'row with a non-numeric value or no calories is skipped.',
              style: text.bodySmall,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'Files laid out like the Indian Nutrient Databank (INDB) '
              'also work: food_code, food_name, energy_kcal, carb_g, '
              'protein_g, fat_g, fibre_g, servings_unit and '
              'unit_serving_energy_kcal. Save the sheet as CSV first. Serving '
              'weights are calculated from the per-serving energy and marked '
              'with ≈.',
              style: text.bodySmall,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'JSON: {"dataset": {"name", "version", "publisher", "licence", '
              '"url"}, "foods": [{"name", "sourceRef", "basis", "per100": '
              '{"calories", "protein", "carbs", "fat", "fibre"}, "servings": '
              '[{"label", "amount"}]}]}',
              style: text.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}
