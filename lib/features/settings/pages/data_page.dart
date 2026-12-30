import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../domain/models/personal_data.dart';
import '../data_export.dart';
import '../providers/settings_providers.dart';
import '../widgets/settings_widgets.dart';

/// Where the data is, how to export it, and how to clear it. Every clear
/// asks first and lists what will go.
class DataPage extends ConsumerStatefulWidget {
  const DataPage({super.key});

  @override
  ConsumerState<DataPage> createState() => _DataPageState();
}

class _DataPageState extends ConsumerState<DataPage> {
  bool _exporting = false;

  Future<void> _export() async {
    setState(() => _exporting = true);
    try {
      await exportPersonalData(ref);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Export failed. Nothing was shared.')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _clear(DataScope scope) async {
    final messenger = ScaffoldMessenger.of(context);
    final done = await confirmClearScope(context, scope);
    if (!done) return;
    ref.invalidate(databaseInfoProvider);
    messenger.showSnackBar(
      SnackBar(content: Text('Cleared ${scope.label.toLowerCase()}.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final db = ref.watch(databaseInfoProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Data')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          const SettingsLabel('LOCAL DATABASE'),
          SettingsGroup(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.xs,
                ),
                child: db.when(
                  loading: () => const SettingsFactRow(
                    label: 'File',
                    value: 'Checking...',
                  ),
                  error: (_, _) => const SettingsFactRow(
                    label: 'File',
                    value: 'Could not read',
                  ),
                  data: (info) => Column(
                    children: [
                      SettingsFactRow(label: 'File', value: info.fileName),
                      SettingsFactRow(
                        label: 'Size',
                        value: info.bytes == null
                            ? 'Unavailable'
                            : formatBytes(info.bytes!),
                      ),
                      SettingsFactRow(
                        label: 'Schema version',
                        value: '${info.schemaVersion}',
                      ),
                      SettingsFactRow(
                        label: 'Stored',
                        value: 'Only on this device',
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),
          const SettingsLabel('EXPORT'),
          Text(
            'Creates one JSON file and opens the share sheet, so you choose '
            'where it goes. NOKKAM does not upload it.',
            style: text.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'INCLUDED',
            style: text.labelSmall?.copyWith(color: p.textSecondary),
          ),
          const SizedBox(height: AppSpacing.xs),
          for (final m in DataScope.values)
            if (m.isModule) _Bullet(m.label),
          const _Bullet('Settings, except credentials'),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'NOT INCLUDED',
            style: text.labelSmall?.copyWith(color: p.textSecondary),
          ),
          const SizedBox(height: AppSpacing.xs),
          const _Bullet('The Google Books API key (a credential)'),
          const _Bullet('Book search and metadata caches (temporary)'),
          const SizedBox(height: AppSpacing.md),
          FilledButton(
            onPressed: _exporting ? null : _export,
            child: Text(_exporting ? 'Preparing...' : 'Export personal data'),
          ),
          const SizedBox(height: AppSpacing.xl),
          const SettingsLabel('CLEAR DATA'),
          Text(
            'Each option asks for confirmation and lists what will be deleted. '
            'Clearing one module keeps the others.',
            style: text.bodySmall?.copyWith(color: p.textSecondary),
          ),
          const SizedBox(height: AppSpacing.md),
          SettingsGroup(
            children: [
              for (final m in DataScope.values)
                if (m.isModule)
                  ListTile(
                    title: Text('Clear ${m.label.toLowerCase()}'),
                    subtitle: Text(
                      m.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _clear(m),
                  ),
              ListTile(
                title: Text(
                  'Clear everything and reset settings',
                  style: TextStyle(color: p.danger),
                ),
                subtitle: Text(
                  DataScope.everything.description,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Icon(Icons.warning_amber_outlined, color: p.danger),
                onTap: () => _clear(DataScope.everything),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('\u2022  '),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    ),
  );
}
