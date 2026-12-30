import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_routes.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/providers.dart';
import '../../../domain/models/health_integration.dart';
import '../providers/health_providers.dart';
import 'health_common.dart';

/// Health Connect status and the actions that change it. Each action runs only
/// when the user taps it. Shown on the Health page and the Integrations page.
class HealthConnectCard extends ConsumerWidget {
  const HealthConnectCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final status = ref.watch(healthConnectStatusProvider);

    return HealthCard(
      title: 'Health Connect',
      child: status.when(
        loading: () =>
            Text('Checking Health Connect...', style: text.bodySmall),
        error: (_, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Could not check Health Connect.', style: text.bodySmall),
            const SizedBox(height: AppSpacing.sm),
            _ActionButton(
              label: 'Try again',
              onPressed: () => ref.invalidate(healthConnectStatusProvider),
            ),
          ],
        ),
        data: (s) => _HealthConnectBody(status: s),
      ),
    );
  }
}

class _HealthConnectBody extends ConsumerWidget {
  const _HealthConnectBody({required this.status});

  final HealthConnectStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final action = ref.watch(healthConnectActionsProvider);
    final actions = ref.read(healthConnectActionsProvider.notifier);
    final source = ref.read(healthDataSourceProvider);

    final (message, buttons) = switch (status.availability) {
      HealthDataAvailability.notSupported => (
        'Health Connect works on Android only. Everything here is tracked '
            'manually.',
        <Widget>[],
      ),
      HealthDataAvailability.providerMissing => (
        'Health Connect is not available on this phone, so steps and sleep '
            'are entered by hand.',
        <Widget>[],
      ),
      HealthDataAvailability.checkFailed => (
        'Could not check Health Connect. NOKKAM works without it.',
        <Widget>[
          _ActionButton(
            label: 'Try again',
            onPressed: () => ref.invalidate(healthConnectStatusProvider),
          ),
        ],
      ),
      HealthDataAvailability.providerUpdateRequired => (
        'Health Connect must be updated before NOKKAM can read it.',
        <Widget>[
          _ActionButton(
            label: 'Update Health Connect',
            onPressed: () => source.installProvider(),
          ),
        ],
      ),
      HealthDataAvailability.permissionNeeded => (
        'Not connected. NOKKAM cannot read Health Connect data yet. Choose '
            'the data types to share, then sync.',
        <Widget>[
          _ActionButton(
            label: 'Connect',
            busy: action.busy,
            primary: true,
            onPressed: () => actions.connect(),
          ),
          _ActionButton(
            label: 'Open Health Connect',
            onPressed: () => source.openProviderSettings(),
          ),
        ],
      ),
      HealthDataAvailability.ready => (
        'Connected: ${_kindsLabel(status.grantedKinds)}.',
        <Widget>[
          _ActionButton(
            label: 'Sync now',
            busy: action.busy,
            onPressed: actions.sync,
          ),
          _ActionButton(
            label: 'Manage permissions',
            busy: action.busy,
            onPressed: () => actions.connect(),
          ),
          _ActionButton(
            label: 'Disconnect',
            busy: action.busy,
            onPressed: actions.disconnect,
          ),
        ],
      ),
    };

    final connected = status.isConnected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(message, style: text.bodySmall),
        if (connected) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            status.lastSyncAt == null
                ? 'Not synced yet.'
                : 'Last successful sync: ${_formatSync(status.lastSyncAt!)}.',
            style: text.bodySmall?.copyWith(color: p.textSecondary),
          ),
          Text(
            'Syncs only when you tap Sync now. It reads the last 30 days, not '
            'in real time.',
            style: text.bodySmall?.copyWith(color: p.textSecondary),
          ),
        ],
        if (status.lastError != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            status.lastError!,
            style: text.bodySmall?.copyWith(color: p.danger),
          ),
        ],
        if (action.message != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(action.message!, style: text.bodySmall),
        ],
        if (buttons.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: buttons,
          ),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () =>
                Navigator.of(context).pushNamed(AppRoute.healthPrivacy.path),
            child: const Text('Health Connect privacy'),
          ),
        ),
      ],
    );
  }

  static String _kindsLabel(Set<HealthDataKind> kinds) {
    if (kinds.isEmpty) return 'no data types';
    final labels = [
      for (final k in HealthDataKind.values)
        if (kinds.contains(k)) k.label,
    ];
    return labels.join(', ');
  }

  static String _formatSync(DateTime t) {
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    return '${formatShortDate(t)} at $hh:$mm';
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.primary = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool busy;

  /// Filled style for the one action the user should take first.
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final onTap = busy ? null : onPressed;
    return primary
        ? FilledButton(onPressed: onTap, child: Text(label))
        : OutlinedButton(onPressed: onTap, child: Text(label));
  }
}
