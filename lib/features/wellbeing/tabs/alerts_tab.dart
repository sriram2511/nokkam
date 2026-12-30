import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../data/providers.dart';
import '../../../domain/models/usage_history.dart';
import '../../dashboard/providers/dashboard_providers.dart';
import '../../health/widgets/health_common.dart';
import '../providers/wellbeing_providers.dart';
import '../sheets/wellbeing_sheets.dart';
import '../widgets/wellbeing_common.dart';

/// Explains why an alert could not be turned on, with a way to fix it.
void showEnableResult(
  BuildContext context,
  WidgetRef ref,
  AlertEnableResult result,
) {
  if (result == AlertEnableResult.enabled) return;
  final (message, label, action) = switch (result) {
    AlertEnableResult.noUsageAccess => (
      'Turn on Usage access first. Alerts need it to see app usage.',
      'Open settings',
      () => ref.read(screenTimeProvider.notifier).openSettings(),
    ),
    AlertEnableResult.notificationsDenied => (
      'NOKKAM needs notification permission to show alerts.',
      'Notification settings',
      () => ref.read(usageMonitorRepositoryProvider).openNotificationSettings(),
    ),
    _ => (
      'Notifications are off for NOKKAM. Turn them on in Android settings to '
          'get alerts.',
      'Notification settings',
      () => ref.read(usageMonitorRepositoryProvider).openNotificationSettings(),
    ),
  };
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        action: SnackBarAction(label: label, onPressed: action),
      ),
    );
}

/// Break reminder settings, the ignore list, permission status and an honest
/// description of how alerts are scheduled.
class WellbeingAlertsTab extends ConsumerWidget {
  const WellbeingAlertsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(usageAlertSettingsProvider);
    return WellbeingScroll(
      children: [
        AsyncSection<UsageAlertSettings>(
          value: settings,
          onRetry: () => ref.invalidate(usageAlertSettingsProvider),
          loadingHeight: 160,
          builder: (s) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _BreakCard(settings: s),
              const SizedBox(height: AppSpacing.md),
              _IgnoreCard(settings: s),
              const SizedBox(height: AppSpacing.md),
              const _StatusCard(),
              const SizedBox(height: AppSpacing.md),
              const _HowItWorksCard(),
            ],
          ),
        ),
      ],
    );
  }
}

class _BreakCard extends ConsumerWidget {
  const _BreakCard({required this.settings});

  final UsageAlertSettings settings;

  Future<void> _timings(
    BuildContext context,
    WidgetRef ref, {
    int? threshold,
    int? minBreak,
  }) async {
    try {
      await ref
          .read(wellbeingActionsProvider)
          .setTimings(
            thresholdMinutes: threshold ?? settings.thresholdMinutes,
            minBreakMinutes: minBreak ?? settings.minBreakMinutes,
          );
    } on ArgumentError catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('${e.message}')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return HealthCard(
      title: 'Break reminders',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Remind me to take a break'),
            subtitle: Text(
              'When one app has been used for ${settings.thresholdMinutes} '
              'minutes without a break.',
            ),
            value: settings.continuousEnabled,
            onChanged: (v) async {
              final result = await ref
                  .read(wellbeingActionsProvider)
                  .setContinuousAlerts(v);
              if (context.mounted) showEnableResult(context, ref, result);
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          _Stepper(
            label: 'Alert after',
            value: settings.thresholdMinutes,
            min: UsageAlertSettings.minThresholdMinutes,
            max: UsageAlertSettings.maxThresholdMinutes,
            step: 5,
            onChanged: (v) => _timings(context, ref, threshold: v),
          ),
          const SizedBox(height: AppSpacing.sm),
          _Stepper(
            label: 'Counts as a break after',
            value: settings.minBreakMinutes,
            min: UsageAlertSettings.minBreakLowMinutes,
            max: UsageAlertSettings.minBreakHighMinutes,
            step: 1,
            onChanged: (v) => _timings(context, ref, minBreak: v),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Time away from the app shorter than the break does not reset the '
            'count.',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: context.palette.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final int step;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(child: Text(label, style: text.bodyMedium)),
        IconButton(
          tooltip: 'Decrease $label',
          icon: const Icon(Icons.remove_circle_outline),
          onPressed: value <= min
              ? null
              : () => onChanged((value - step).clamp(min, max)),
        ),
        SizedBox(
          width: 64,
          child: Text(
            '$value min',
            textAlign: TextAlign.center,
            style: text.titleSmall,
          ),
        ),
        IconButton(
          tooltip: 'Increase $label',
          icon: const Icon(Icons.add_circle_outline),
          onPressed: value >= max
              ? null
              : () => onChanged((value + step).clamp(min, max)),
        ),
      ],
    );
  }
}

class _IgnoreCard extends ConsumerWidget {
  const _IgnoreCard({required this.settings});

  final UsageAlertSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = ref.read(wellbeingActionsProvider);
    final apps = candidateUsageApps(ref);
    final labels = {for (final a in apps) a.packageName: a.label};
    final ignored = settings.ignoredPackages.toList()
      ..sort(
        (a, b) => (labels[a] ?? a).toLowerCase().compareTo(
          (labels[b] ?? b).toLowerCase(),
        ),
      );
    final available = [
      for (final a in apps)
        if (!settings.ignoredPackages.contains(a.packageName)) a,
    ];

    return HealthCard(
      title: 'Apps left out of break reminders',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Useful for maps or music apps you keep open on purpose. These '
            'apps still count toward your totals and targets.',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: context.palette.textSecondary),
          ),
          const SizedBox(height: AppSpacing.md),
          if (ignored.isEmpty)
            Text(
              'No apps ignored.',
              style: Theme.of(context).textTheme.bodyMedium,
            )
          else
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                for (final pkg in ignored)
                  InputChip(
                    label: Text(labels[pkg] ?? pkg),
                    onDeleted: () => actions.setIgnored(pkg, ignored: false),
                    deleteButtonTooltipMessage:
                        'Stop ignoring ${labels[pkg] ?? pkg}',
                  ),
              ],
            ),
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Ignore an app'),
            onPressed: () async {
              final picked = await showAppPickerSheet(
                context,
                title: 'Ignore in break reminders',
                apps: available,
              );
              if (picked != null) {
                await actions.setIgnored(picked.packageName, ignored: true);
              }
            },
          ),
        ],
      ),
    );
  }
}

class _StatusCard extends ConsumerWidget {
  const _StatusCard();

  String _checked(DateTime? at) {
    if (at == null) return 'Not yet';
    final h = at.hour.toString().padLeft(2, '0');
    final m = at.minute.toString().padLeft(2, '0');
    return 'Today at $h:$m';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(usageAccessProvider).value;
    final notif = ref.watch(notificationAccessProvider).value;
    final status = ref.watch(monitorStatusProvider).value;
    final settings = ref.watch(usageAlertSettingsProvider).value;
    final text = Theme.of(context).textTheme;

    final statusText = switch (status?.status) {
      'ok' => 'Working',
      'no_usage_access' => 'Stopped: usage access was turned off',
      'notifications_blocked' => 'Waiting: notifications are off',
      'error' => 'The last check failed',
      _ => settings?.anyEnabled == true ? 'Waiting for the first check' : 'Off',
    };

    Widget row(String label, String value, {Widget? trailing}) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        children: [
          Expanded(child: Text(label, style: text.bodyMedium)),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: text.titleSmall,
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpacing.sm),
            trailing,
          ],
        ],
      ),
    );

    return HealthCard(
      title: 'Status',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row(
            'Usage access',
            access == null ? '...' : (access ? 'On' : 'Off'),
            trailing: access == false
                ? TextButton(
                    onPressed: () =>
                        ref.read(screenTimeProvider.notifier).openSettings(),
                    child: const Text('Open'),
                  )
                : null,
          ),
          row(
            'Notifications',
            switch (notif) {
              NotificationAccess.granted => 'Allowed',
              NotificationAccess.denied => 'Not asked yet',
              NotificationAccess.blocked => 'Off',
              null => '...',
            },
            trailing: notif == NotificationAccess.blocked
                ? TextButton(
                    onPressed: () => ref
                        .read(usageMonitorRepositoryProvider)
                        .openNotificationSettings(),
                    child: const Text('Open'),
                  )
                : null,
          ),
          row('Background checks', statusText),
          row('Last check', _checked(status?.lastCheckAt)),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () {
                ref.invalidate(usageAccessProvider);
                ref.invalidate(notificationAccessProvider);
                ref.invalidate(monitorStatusProvider);
              },
              child: const Text('Refresh status'),
            ),
          ),
        ],
      ),
    );
  }
}

class _HowItWorksCard extends StatelessWidget {
  const _HowItWorksCard();

  @override
  Widget build(BuildContext context) {
    return const HealthCard(
      title: 'How alerts work',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InfoNote(
            'Alerts may arrive late. Android does not tell apps the moment '
            'you cross a limit, and it may delay or batch usage events.',
          ),
          SizedBox(height: AppSpacing.sm),
          InfoNote(
            'NOKKAM does not run all the time. It sets one low-power timer '
            'that Android may postpone, especially when the phone is idle, in '
            'battery saver, or restricted for this app. It does not wake the '
            'phone just to check.',
          ),
          SizedBox(height: AppSpacing.sm),
          InfoNote(
            'A "continuous session" is one app used without a break of the '
            'length above. It is not your total for the day.',
          ),
          SizedBox(height: AppSpacing.sm),
          InfoNote(
            'If you restart the phone, checks resume after it starts. Usage '
            'during a restart may be missing.',
          ),
        ],
      ),
    );
  }
}
