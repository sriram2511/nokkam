import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../data/providers.dart';
import '../../../domain/models/health_integration.dart';
import '../../../domain/models/usage_history.dart';
import '../../health/providers/health_providers.dart';
import '../../health/widgets/health_connect_card.dart';
import '../../nutrition/providers/nutrition_providers.dart';
import '../providers/settings_providers.dart';
import '../widgets/settings_widgets.dart';

/// Status of the outside connections NOKKAM can use, and the actions for the
/// ones that need the user's permission. Nothing here connects on its own.
class IntegrationsPage extends ConsumerWidget {
  const IntegrationsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final health = ref.watch(healthConnectStatusProvider);
    final usage = ref.watch(usageAccessGrantedProvider);
    final notifications = ref.watch(notificationAccessProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Integrations')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          const SettingsLabel('CONNECTIONS'),
          SettingsGroup(
            children: [
              _Row(
                title: 'Health Connect',
                status: health.when(
                  loading: () => 'Checking...',
                  error: (_, _) => 'Could not check',
                  data: _healthLabel,
                ),
              ),
              _Row(
                title: 'Usage access',
                status: usage.when(
                  loading: () => 'Checking...',
                  error: (_, _) => 'Could not check',
                  data: (granted) => granted ? 'Granted' : 'Not granted',
                ),
                actionLabel: usage.value == false ? 'Open settings' : null,
                onAction: () async {
                  await ref
                      .read(screenTimeRepositoryProvider)
                      .openUsageAccessSettings();
                  ref.invalidate(usageAccessGrantedProvider);
                },
              ),
              _Row(
                title: 'Notifications',
                status: notifications.when(
                  loading: () => 'Checking...',
                  error: (_, _) => 'Could not check',
                  data: _notificationLabel,
                ),
                actionLabel: switch (notifications.value) {
                  NotificationAccess.denied => 'Allow',
                  NotificationAccess.blocked => 'Open settings',
                  _ => null,
                },
                onAction: () async {
                  final repo = ref.read(usageMonitorRepositoryProvider);
                  if (notifications.value == NotificationAccess.blocked) {
                    await repo.openNotificationSettings();
                  } else {
                    await repo.requestNotificationPermission();
                  }
                  ref.invalidate(notificationAccessProvider);
                },
              ),
              const _Row(
                title: 'Wearables',
                status: 'Not available in this version',
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          const HealthConnectCard(),
          const SizedBox(height: AppSpacing.lg),
          const SettingsLabel('FOOD DATABASE'),
          const _FoodDatabaseCard(),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Health Connect is optional. Without it, steps and sleep are '
            'entered by hand.',
            style: text.bodySmall?.copyWith(color: p.textSecondary),
          ),
        ],
      ),
    );
  }

  static String _healthLabel(HealthConnectStatus s) => switch (s.availability) {
    HealthDataAvailability.ready =>
      'Connected (${s.grantedKinds.length} of ${HealthDataKind.values.length} data types)',
    HealthDataAvailability.permissionNeeded => 'Not connected',
    HealthDataAvailability.providerUpdateRequired => 'Update required',
    HealthDataAvailability.providerMissing => 'Not available on this device',
    HealthDataAvailability.checkFailed => 'Could not check',
    HealthDataAvailability.notSupported => 'Android only',
  };

  static String _notificationLabel(NotificationAccess a) => switch (a) {
    NotificationAccess.granted => 'Allowed',
    NotificationAccess.denied => 'Not allowed yet',
    NotificationAccess.blocked => 'Blocked',
  };
}

/// The bundled South Indian food dataset: status, version, size, offline use
/// and the estimate disclaimer. It is a local file, not an external service.
class _FoodDatabaseCard extends ConsumerWidget {
  const _FoodDatabaseCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final status = ref.watch(bundledFoodStatusProvider);

    return SettingsGroup(
      children: [
        status.when(
          loading: () => const _FoodFacts(
            status: 'Loading...',
            version: '...',
            foods: '...',
            offline: '...',
          ),
          error: (_, _) => const _FoodFacts(
            status: 'Error',
            version: '-',
            foods: '-',
            offline: 'No',
          ),
          data: (s) => s.error != null
              ? _FoodFacts(
                  status: 'Error: ${s.error}',
                  version: '-',
                  foods: '-',
                  offline: 'No',
                )
              : _FoodFacts(
                  status: s.available ? 'Available' : 'Not on this device',
                  version: s.version ?? '-',
                  foods: '${s.foodCount}',
                  offline: s.available ? 'Yes, works without internet' : 'No',
                ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
          child: Text(
            'Nutrition values are estimates generated for NOKKAM. They are not '
            'laboratory-verified and vary with recipe, oil, portion and '
            'preparation. Use them for rough tracking only.',
            style: text.bodySmall?.copyWith(color: p.textSecondary),
          ),
        ),
      ],
    );
  }
}

class _FoodFacts extends StatelessWidget {
  const _FoodFacts({
    required this.status,
    required this.version,
    required this.foods,
    required this.offline,
  });

  final String status;
  final String version;
  final String foods;
  final String offline;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _Facts(label: 'Dataset', value: 'South Indian foods'),
        _Facts(label: 'Status', value: status),
        _Facts(label: 'Version', value: version),
        _Facts(label: 'Foods', value: foods),
        _Facts(label: 'Offline', value: offline),
      ],
    );
  }
}

class _Facts extends StatelessWidget {
  const _Facts({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      child: SettingsFactRow(label: label, value: value),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.title,
    required this.status,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String status;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SettingsFactRow(label: title, value: status),
          if (actionLabel != null && onAction != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: onAction, child: Text(actionLabel!)),
            ),
        ],
      ),
    );
  }
}
