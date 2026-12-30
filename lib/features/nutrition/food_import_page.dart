import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import '../../data/providers.dart';
import '../../domain/models/food.dart';
import '../../domain/services/food_import_parser.dart';
import '../dashboard/widgets/dashboard_primitives.dart';
import 'food_library_page.dart';

/// Choose a CSV or JSON file, check what it contains, say where it came
/// from, and import it. Nothing is stored until you confirm.
class FoodImportPage extends ConsumerStatefulWidget {
  const FoodImportPage({super.key});

  @override
  ConsumerState<FoodImportPage> createState() => _FoodImportPageState();
}

class _FoodImportPageState extends ConsumerState<FoodImportPage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _version = TextEditingController();
  final _publisher = TextEditingController();
  final _licence = TextEditingController();
  final _url = TextEditingController();

  String? _fileName;
  FoodImportPreview? _preview;
  FoodImportOutcome? _outcome;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _version.dispose();
    _publisher.dispose();
    _licence.dispose();
    _url.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file = await ref.read(foodFileSourceProvider).pickTextFile();
      if (file == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      // Let the spinner paint before parsing a large file.
      await Future<void>.delayed(Duration.zero);
      final preview = FoodImportParser.parse(file.content);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _fileName = file.name;
        _preview = preview;
        _outcome = null;
        final info = preview.dataset;
        _name.text = info?.name ?? _nameFromFile(file.name);
        _version.text = info?.version ?? '';
        _publisher.text = info?.publisher ?? '';
        _licence.text = info?.licence ?? '';
        _url.text = info?.url ?? '';
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not read that file.';
        });
      }
    }
  }

  static String _nameFromFile(String file) {
    final dot = file.lastIndexOf('.');
    return dot > 0 ? file.substring(0, dot) : file;
  }

  String? _opt(TextEditingController c) {
    final t = c.text.trim();
    return t.isEmpty ? null : t;
  }

  Future<void> _import(FoodImportPreview preview) async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final outcome = await ref
          .read(foodRepositoryProvider)
          .importDataset(
            FoodDatasetInfo(
              name: _name.text.trim(),
              version: _opt(_version),
              publisher: _opt(_publisher),
              licence: _opt(_licence),
              url: _opt(_url),
            ),
            preview.foods,
          );
      if (mounted) {
        setState(() {
          _busy = false;
          _outcome = outcome;
          _preview = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not import. Nothing was saved.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final preview = _preview;
    final outcome = _outcome;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Import foods'),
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
          Text(
            'Only import data you have the right to use. NOKKAM saves the '
            'dataset name, version and licence you enter below next to every '
            'imported food, so you can always see where a value came from.',
            style: text.bodySmall,
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _choose,
                  icon: const Icon(Icons.upload_file_outlined, size: 18),
                  label: Text(
                    _fileName == null ? 'Choose file' : 'Choose another file',
                  ),
                ),
              ),
              TextButton(
                onPressed: () => showFoodFileFormatHelp(context),
                child: const Text('File format'),
              ),
            ],
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(top: AppSpacing.md),
              child: SectionLoading(),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: Text(
                _error!,
                style: text.bodyMedium?.copyWith(color: p.danger),
              ),
            ),
          if (outcome != null) ...[
            const SizedBox(height: AppSpacing.md),
            DashboardCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Import complete', style: text.titleMedium),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    '${outcome.added} added, ${outcome.updated} updated.',
                    style: text.bodyMedium,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Done'),
                  ),
                ],
              ),
            ),
          ],
          if (preview != null) ...[
            const SizedBox(height: AppSpacing.md),
            if (preview.fatalError != null)
              DashboardCard(child: InlineError(message: preview.fatalError!))
            else ...[
              _PreviewCard(fileName: _fileName!, preview: preview),
              if (preview.hasFoods) ...[
                const SizedBox(height: AppSpacing.md),
                _MetadataForm(
                  formKey: _formKey,
                  name: _name,
                  version: _version,
                  publisher: _publisher,
                  licence: _licence,
                  url: _url,
                ),
                const SizedBox(height: AppSpacing.lg),
                FilledButton(
                  onPressed: _busy ? null : () => _import(preview),
                  child: Text('Import ${preview.foods.length} foods'),
                ),
              ],
            ],
          ],
        ],
      ),
    );
  }
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.fileName, required this.preview});

  final String fileName;
  final FoodImportPreview preview;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final skipped = preview.skipped;
    return DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(fileName, style: text.titleSmall),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '${preview.foods.length} foods ready to import',
            style: text.bodyMedium,
          ),
          Text(
            '${preview.servingCount} serving sizes'
            '${preview.derivedServingCount > 0 ? ' (${preview.derivedServingCount} calculated from per-serving values)' : ''}',
            style: text.bodySmall,
          ),
          if (skipped.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              '${skipped.length} rows skipped',
              style: text.bodyMedium?.copyWith(color: p.danger),
            ),
            for (final s in skipped.take(8))
              Text('Row ${s.row}: ${s.reason}', style: text.bodySmall),
            if (skipped.length > 8)
              Text('and ${skipped.length - 8} more.', style: text.bodySmall),
          ],
        ],
      ),
    );
  }
}

class _MetadataForm extends StatelessWidget {
  const _MetadataForm({
    required this.formKey,
    required this.name,
    required this.version,
    required this.publisher,
    required this.licence,
    required this.url,
  });

  final GlobalKey<FormState> formKey;
  final TextEditingController name;
  final TextEditingController version;
  final TextEditingController publisher;
  final TextEditingController licence;
  final TextEditingController url;

  @override
  Widget build(BuildContext context) {
    return Form(
      key: formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Where is this data from?',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          TextFormField(
            controller: name,
            maxLength: 80,
            decoration: const InputDecoration(
              labelText: 'Dataset name',
              counterText: '',
            ),
            validator: (v) =>
                (v ?? '').trim().isEmpty ? 'Enter the dataset name' : null,
          ),
          const SizedBox(height: AppSpacing.md),
          TextFormField(
            controller: version,
            decoration: const InputDecoration(
              labelText: 'Version or year (optional)',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextFormField(
            controller: publisher,
            decoration: const InputDecoration(
              labelText: 'Publisher (optional)',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextFormField(
            controller: licence,
            decoration: const InputDecoration(
              labelText: 'Licence or permission (recommended)',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextFormField(
            controller: url,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'Link (optional)'),
          ),
        ],
      ),
    );
  }
}
