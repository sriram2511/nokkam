import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_routes.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../domain/models/screen_time.dart';
import '../providers/dashboard_providers.dart';
import 'dashboard_primitives.dart';

class ScreenTimeCard extends ConsumerWidget {
  const ScreenTimeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(screenTimeProvider);

    return DashboardCard(
      onTap: () => AppNavigator.open(context, AppRoute.digitalWellbeing),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(title: 'Screen time'),
          const SizedBox(height: AppSpacing.sm),
          // Keep showing the previous value while a refresh is in flight.
          if (async.isLoading && !async.hasValue)
            const SectionLoading()
          else if (async.hasError && !async.hasValue)
            InlineError(
              message: "Couldn't read screen time.",
              onRetry: () => ref.read(screenTimeProvider.notifier).refresh(),
            )
          else
            switch (async.requireValue) {
              ScreenTimeUnsupported() => Text(
                'Screen time is only available on Android.',
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: context.palette.textSecondary),
              ),
              ScreenTimePermissionMissing() => _PermissionPrompt(
                onOpenSettings: () =>
                    ref.read(screenTimeProvider.notifier).openSettings(),
              ),
              ScreenTimeAvailable(:final summary) => _Usage(summary: summary),
            },
        ],
      ),
    );
  }
}

class _PermissionPrompt extends StatelessWidget {
  const _PermissionPrompt({required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Screen time access is not enabled.', style: text.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'NOKKAM needs Usage access to show how long you use your phone '
          'today. The data is read on this device and is not uploaded.',
          style: text.bodySmall,
        ),
        const SizedBox(height: AppSpacing.sm),
        OutlinedButton(
          onPressed: onOpenSettings,
          child: const Text('Open usage access settings'),
        ),
      ],
    );
  }
}

class _Usage extends StatelessWidget {
  const _Usage({required this.summary});

  final ScreenTimeDailySummary summary;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final top = summary.topAppLabel;

    if (summary.total == Duration.zero && top == null) {
      return Text(
        'No usage recorded yet today.',
        style: text.bodyMedium?.copyWith(color: context.palette.textSecondary),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          formatDuration(summary.total),
          style: text.titleMedium?.copyWith(fontSize: 22),
        ),
        const SizedBox(height: 2),
        Text('Total today', style: text.bodySmall),
        if (top != null) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            summary.topAppDuration == null
                ? top
                : '$top · ${formatDuration(summary.topAppDuration!)}',
            style: text.titleSmall,
          ),
          Text('Most used', style: text.bodySmall),
        ],
      ],
    );
  }
}
