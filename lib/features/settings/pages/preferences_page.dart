import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../data/providers.dart';
import '../../../domain/models/user_preferences.dart';
import '../providers/settings_providers.dart';
import '../widgets/settings_widgets.dart';

/// The default unit system for new entries. Records that already exist keep
/// the unit they were saved with.
class PreferencesPage extends ConsumerWidget {
  const PreferencesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(unitSystemProvider).value ?? UnitSystem.metric;
    final text = Theme.of(context).textTheme;
    final p = context.palette;

    return Scaffold(
      appBar: AppBar(title: const Text('Preferences')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          const SettingsLabel('UNITS'),
          Text('Default units for new entries', style: text.titleSmall),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'New weight entries start in ${units.weightUnitLabel}. Existing '
            'records keep the unit they were saved with, and charts and '
            'history are not converted.',
            style: text.bodySmall?.copyWith(color: p.textSecondary),
          ),
          const SizedBox(height: AppSpacing.md),
          SegmentedButton<UnitSystem>(
            showSelectedIcon: false,
            segments: [
              for (final u in UnitSystem.values)
                ButtonSegment(value: u, label: Text(u.label)),
            ],
            selected: {units},
            onSelectionChanged: (s) =>
                ref.read(settingsRepositoryProvider).setUnitSystem(s.first),
          ),
        ],
      ),
    );
  }
}
