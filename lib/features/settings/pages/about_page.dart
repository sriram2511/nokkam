import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../shell/nokkam_wordmark.dart';
import '../providers/settings_providers.dart';
import '../widgets/settings_widgets.dart';

/// App name, version and what NOKKAM does with your data.
class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final info = ref.watch(appInfoProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          const NokkamWordmark(size: 24),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Purpose. Progress. Perspective.',
            style: text.bodySmall?.copyWith(color: p.textSecondary),
          ),
          const SizedBox(height: AppSpacing.lg),
          SettingsGroup(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.xs,
                ),
                child: SettingsFactRow(
                  label: 'Version',
                  value: info.when(
                    loading: () => 'Checking...',
                    error: (_, _) => 'Unavailable',
                    data: (i) => '${i.version} (${i.buildNumber})',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),
          const SettingsLabel('PRIVACY'),
          const _Point(
            'Your data is stored in a database on this device. NOKKAM has no '
            'account and no server of its own.',
          ),
          const _Point(
            'This version includes no analytics or advertising code.',
          ),
          const _Point(
            'The AI Assistant is off until you turn it on. When it is on, a '
            'question sends only the figures it needs, after you have agreed '
            'to external requests.',
          ),
          const _Point(
            'Exports are saved only where you choose through the share sheet. '
            'Nothing is uploaded by NOKKAM.',
          ),
          const _Point(
            'Health Connect is optional and connects only when you allow it. Wearables are not connected in this version.',
          ),
        ],
      ),
    );
  }
}

class _Point extends StatelessWidget {
  const _Point(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.md),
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
