import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../domain/models/screen_time.dart';
import '../../../domain/services/usage_insights.dart';
import '../../dashboard/providers/dashboard_providers.dart';
import '../../dashboard/widgets/dashboard_primitives.dart';
import '../../discipline/widgets/discipline_common.dart';
import '../../health/widgets/health_common.dart';
import '../providers/wellbeing_providers.dart';
import '../widgets/wellbeing_common.dart';

/// Today's usage. The figures come from the same provider as the Dashboard
/// card, so the two always agree.
class WellbeingTodayTab extends ConsumerWidget {
  const WellbeingTodayTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(screenTimeProvider);
    final notifier = ref.read(screenTimeProvider.notifier);

    Widget body;
    if (async.isLoading && !async.hasValue) {
      body = const HealthCard(child: SectionLoading(height: 120));
    } else if (async.hasError && !async.hasValue) {
      body = HealthCard(
        child: InlineError(
          message: "Couldn't read screen time.",
          onRetry: notifier.refresh,
        ),
      );
    } else {
      body = switch (async.requireValue) {
        ScreenTimeUnsupported() => const HealthCard(
          child: EmptyHint(
            message: 'Screen time is only available on Android.',
          ),
        ),
        ScreenTimePermissionMissing() => UsageAccessExplainer(
          onOpenSettings: notifier.openSettings,
        ),
        ScreenTimeAvailable(:final summary) => _Available(summary: summary),
      };
    }
    return WellbeingScroll(onRefresh: notifier.refresh, children: [body]);
  }
}

/// Explains Usage Access before sending the user to Android settings.
class UsageAccessExplainer extends StatelessWidget {
  const UsageAccessExplainer({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    return HealthCard(
      title: 'Usage access needed',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'To show how long you use your phone, NOKKAM needs the Android '
            '"Usage access" permission.',
            style: text.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'What it allows: reading which app was on screen and when. '
            'What NOKKAM does with it: totals, history and break reminders, '
            'all on this device. Nothing is uploaded, and NOKKAM cannot see '
            'what happens inside other apps.',
            style: text.bodySmall?.copyWith(color: p.textSecondary),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'In Android settings, choose NOKKAM and turn on "Permit usage '
            'access". You can turn it off there at any time.',
            style: text.bodySmall?.copyWith(color: p.textSecondary),
          ),
          const SizedBox(height: AppSpacing.md),
          FilledButton(
            onPressed: onOpenSettings,
            child: const Text('Open Usage Access settings'),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Without it, this page stays empty. The rest of NOKKAM is not '
            'affected.',
            style: text.bodySmall?.copyWith(color: p.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _Available extends ConsumerWidget {
  const _Available({required this.summary});

  final ScreenTimeDailySummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goals = ref.watch(usageGoalsProvider).value ?? const [];
    final settings = ref.watch(usageAlertSettingsProvider).value;
    final dailyGoal = goals.where((g) => g.isTotal).firstOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TotalsCard(summary: summary),
        if (dailyGoal != null) ...[
          const SizedBox(height: AppSpacing.md),
          HealthCard(
            title: 'Daily target',
            child: GoalProgressView(
              progress: goalProgressFor(dailyGoal, summary),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        _AppsCard(summary: summary),
        const SizedBox(height: AppSpacing.md),
        _RunsCard(
          summary: summary,
          thresholdMinutes: settings?.thresholdMinutes ?? 15,
        ),
        const SizedBox(height: AppSpacing.md),
        const HealthCard(
          title: 'About these numbers',
          child: InfoNote(
            'Android may deliver usage events late or in batches, so figures '
            'can lag behind what you just did, and they are not exact. '
            'Foreground time counts an app while it is on screen. App opens '
            'are estimated from foreground events, not counted by Android. '
            'Pull down to refresh.',
          ),
        ),
      ],
    );
  }
}

/// A progress bar and a plain sentence for a target.
class GoalProgressView extends StatelessWidget {
  const GoalProgressView({super.key, required this.progress});

  final GoalProgress progress;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final message = switch (progress.status) {
      GoalStatus.reached =>
        progress.over == Duration.zero
            ? 'Target reached.'
            : '${formatDuration(progress.over)} over the target.',
      GoalStatus.near => '${formatDuration(progress.remaining)} left.',
      GoalStatus.under => '${formatDuration(progress.remaining)} left.',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LabeledBar(
          label:
              '${formatDuration(progress.used)} of '
              '${formatDuration(progress.target)}',
          fraction: progress.fraction,
          trailing: '${(progress.fraction * 100).round()}%',
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          message,
          style: text.bodySmall?.copyWith(
            color: progress.status == GoalStatus.reached
                ? p.danger
                : p.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _TotalsCard extends StatelessWidget {
  const _TotalsCard({required this.summary});

  final ScreenTimeDailySummary summary;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final screen = summary.screenInteractive;
    final longest = summary.longestRun;

    if (summary.total == Duration.zero && summary.apps.isEmpty) {
      return const HealthCard(
        title: 'Today',
        child: EmptyHint(message: 'No app usage recorded yet today.'),
      );
    }
    return HealthCard(
      title: 'Today',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            formatDuration(summary.total),
            style: text.titleMedium?.copyWith(fontSize: 28),
          ),
          Text('Foreground app time', style: text.bodySmall),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: _Stat(
                  label: 'Screen on',
                  value: screen == null ? '--' : formatDuration(screen),
                ),
              ),
              Expanded(
                child: _Stat(
                  label: 'App opens (approx.)',
                  value: '${summary.opens}',
                ),
              ),
              Expanded(
                child: _Stat(
                  label: 'Longest run',
                  value: longest == null ? '--' : formatDuration(longest),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Foreground time counts apps on screen. Screen on counts the '
            'whole time the display was lit, including the lock screen and '
            'launcher, so it is usually higher. Longest run is one stretch '
            'in one app, not your daily total.',
            style: text.bodySmall?.copyWith(color: p.textSecondary),
          ),
          if (aggregateDiffers(summary.total, summary.aggregateTotal)) ...[
            const SizedBox(height: AppSpacing.sm),
            InfoNote(
              "Android's own daily summary reports "
              '${formatDuration(summary.aggregateTotal!)}. It groups time '
              'differently, so small differences are normal.',
            ),
          ],
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      label: '$label, ${value == '--' ? 'not available' : value}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: text.titleSmall),
          const SizedBox(height: 2),
          Text(label, style: text.bodySmall),
        ],
      ),
    );
  }
}

class _AppsCard extends StatelessWidget {
  const _AppsCard({required this.summary});

  final ScreenTimeDailySummary summary;

  static const _shown = 8;

  @override
  Widget build(BuildContext context) {
    final apps = summary.apps.take(_shown).toList();
    if (apps.isEmpty) return const SizedBox.shrink();
    final top = apps.first.foreground.inMilliseconds;
    return HealthCard(
      title: 'Most used today',
      child: Column(
        children: [
          for (var i = 0; i < apps.length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpacing.md),
            LabeledBar(
              label:
                  '${apps[i].label} \u00B7 ${apps[i].opens} '
                  '${apps[i].opens == 1 ? 'open' : 'opens'}',
              fraction: top == 0 ? 0 : apps[i].foreground.inMilliseconds / top,
              trailing: formatDuration(apps[i].foreground),
            ),
          ],
          if (summary.apps.length > _shown) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              '${summary.apps.length - _shown} more apps not shown',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _RunsCard extends StatelessWidget {
  const _RunsCard({required this.summary, required this.thresholdMinutes});

  final ScreenTimeDailySummary summary;
  final int thresholdMinutes;

  String _time(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final runs = [...summary.longRuns]
      ..sort((a, b) => b.duration.compareTo(a.duration));
    return HealthCard(
      title: 'Long continuous sessions',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'One app used without a break, at least $thresholdMinutes min. '
            'This is different from your total for the day.',
            style: text.bodySmall?.copyWith(color: p.textSecondary),
          ),
          const SizedBox(height: AppSpacing.md),
          if (runs.isEmpty)
            Text('None today.', style: text.bodyMedium)
          else
            for (final r in runs.take(6))
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(r.label, style: text.bodyMedium),
                          Text(
                            r.ongoing
                                ? 'From ${_time(r.start)}, still open'
                                : '${_time(r.start)} to ${_time(r.end)}',
                            style: text.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    Text(formatDuration(r.duration), style: text.titleSmall),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
