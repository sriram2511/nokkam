import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../data/providers.dart';
import '../../../domain/models/app_theme_mode.dart';
import '../../../core/theme/app_palette.dart';
import '../widgets/settings_widgets.dart';

/// Light, dark or follow the system. Uses the NOKKAM palette in both modes.
class AppearancePage extends ConsumerWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider).value ?? AppThemeMode.system;
    final text = Theme.of(context).textTheme;
    final p = context.palette;

    return Scaffold(
      appBar: AppBar(title: const Text('Appearance')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          const SettingsLabel('APPEARANCE'),
          Text('Theme', style: text.titleSmall),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'System follows your phone setting.',
            style: text.bodySmall?.copyWith(color: p.textSecondary),
          ),
          const SizedBox(height: AppSpacing.md),
          SegmentedButton<AppThemeMode>(
            showSelectedIcon: false,
            segments: [
              for (final m in AppThemeMode.values)
                ButtonSegment(value: m, label: Text(m.label)),
            ],
            selected: {mode},
            onSelectionChanged: (s) =>
                ref.read(settingsRepositoryProvider).setThemeMode(s.first),
          ),
        ],
      ),
    );
  }
}
