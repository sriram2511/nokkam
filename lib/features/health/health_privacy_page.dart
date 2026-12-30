import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';

/// Set this to the published policy's address before a public release. Until
/// then the page is the policy, and no URL is invented.
const String? healthPrivacyPolicyUrl = null;

/// Plain-language notice about Health Connect data. Health Connect opens it
/// from NOKKAM's permission entry, and it is linked from the Health page.
class HealthPrivacyPage extends StatelessWidget {
  const HealthPrivacyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;

    Widget section(String title, List<String> lines) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: text.titleSmall),
          const SizedBox(height: AppSpacing.xs),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: Text(line, style: text.bodyMedium),
            ),
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Health Connect privacy'),
        shape: Border(bottom: BorderSide(color: p.border)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          section('What NOKKAM reads', const [
            'Only what you allow in Health Connect: steps, distance, calories '
                'burned, sleep, weight, body fat and workouts.',
            'Sleep is read as sessions: start and end times, the app that wrote '
                'each one, and sleep stages when that app provides them.',
            'NOKKAM asks for read access only. It never writes to Health '
                'Connect.',
          ]),
          section('How it is used', const [
            'Imported values appear on the Health, Dashboard and Insights '
                'pages, next to your manual entries.',
            'If you use the AI Assistant and agree to send data, the health '
                'values it includes are sent to the AI provider. The Data sent '
                'preview shows them before each request.',
          ]),
          section('Where it is stored', const [
            'Imported records are saved in NOKKAM\'s database on this phone. '
                'NOKKAM has no server of its own.',
            'Each imported record is marked as Health Connect. A sync never '
                'changes or removes your manual entries.',
          ]),
          section('When it is read', const [
            'Data is read only when you tap Sync now. Nothing runs in the '
                'background, and nothing is real-time.',
            'The first sync reads the last 30 days. Later syncs read changes '
                'since the last one, and the last few days again.',
          ]),
          section('Your control', const [
            'Turn off any data type in the Health Connect permission screen, '
                'or tap Disconnect on the Health page.',
            'Records already imported stay on this phone after you disconnect. '
                'NOKKAM does not yet offer a way to delete imported records in '
                'bulk.',
          ]),
          if (healthPrivacyPolicyUrl != null)
            Text(
              'Full policy: $healthPrivacyPolicyUrl',
              style: text.bodySmall?.copyWith(color: p.textSecondary),
            ),
        ],
      ),
    );
  }
}
