import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/providers.dart';
import '../../../domain/models/health_integration.dart';
import '../../../domain/models/health_metric.dart';
import '../../../domain/models/sleep.dart';
import '../../../domain/services/sleep_day_resolver.dart';
import '../../dashboard/providers/dashboard_providers.dart';
import '../health_metric_spec.dart';
import '../providers/health_providers.dart';
import '../sheets/metric_entry_sheet.dart';
import '../widgets/health_common.dart';
import '../widgets/metric_panel.dart';
import 'tab_scroll.dart';

/// Sleep from Health Connect, shown first. Manual entry is a secondary action
/// for days when no provider has sleep data.
class SleepTab extends ConsumerWidget {
  const SleepTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(healthConnectStatusProvider);
    final sessions = ref.watch(healthSleepSessionsProvider);
    final today = ref.watch(todayProvider);
    final sleepRecords = ref.watch(
      healthMetricsProvider(HealthMetricType.sleepMinutes),
    );
    final sessionList = sessions.value ?? const <SleepSession>[];
    final hasRecords = (sleepRecords.value?.isNotEmpty ?? false);

    final source = status.when(
      loading: () => null,
      // A failed check is shown the same way as an unusable provider, with a
      // retry action.
      error: (_, _) => const HealthConnectStatus(
        availability: HealthDataAvailability.checkFailed,
      ),
      data: (s) => s,
    );

    return TabScroll(
      children: [
        if (source == null)
          HealthCard(
            title: 'Sleep from Health Connect',
            child: Text(
              'Checking Health Connect...',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          )
        else
          _SleepSourceCard(status: source, hasSessions: sessionList.isNotEmpty),
        if (sessionList.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          _LastNightCard(sessions: sessionList, today: today),
        ],
        if (hasRecords) ...[
          const SizedBox(height: AppSpacing.md),
          const MetricPanel(type: HealthMetricType.sleepMinutes),
        ],
        const SizedBox(height: AppSpacing.sm),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () =>
                showMetricEntrySheet(context, HealthMetricType.sleepMinutes),
            child: const Text('Log sleep by hand'),
          ),
        ),
        Text(
          'Sleep quality is not shown. It will appear only when a reliable '
          'source, such as a connected wearable, provides it.',
          style: Theme.of(context).textTheme.labelMedium,
        ),
      ],
    );
  }
}

/// What is needed before sleep can be imported, and the action that does it.
class _SleepSourceCard extends ConsumerWidget {
  const _SleepSourceCard({required this.status, required this.hasSessions});

  final HealthConnectStatus status;
  final bool hasSessions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final action = ref.watch(healthConnectActionsProvider);
    final actions = ref.read(healthConnectActionsProvider.notifier);
    final source = ref.read(healthDataSourceProvider);
    final sleepGranted = status.grantedKinds.contains(HealthDataKind.sleep);

    void connectSleep() => actions.connect(kinds: {HealthDataKind.sleep});
    void sync() => actions.sync();

    final (message, buttons) = switch (status.availability) {
      HealthDataAvailability.checkFailed => (
        'Could not check Health Connect. Sleep appears here once the check '
            'works.',
        <Widget>[
          _SleepButton(
            label: 'Try again',
            primary: true,
            onPressed: () => ref.invalidate(healthConnectStatusProvider),
          ),
        ],
      ),
      HealthDataAvailability.notSupported => (
        'Sleep is imported from Health Connect, which works on Android only. '
            'Sleep can be logged by hand.',
        <Widget>[],
      ),
      HealthDataAvailability.providerMissing => (
        'Health Connect is not available on this phone. It holds sleep from '
            'Samsung Health and Google Fit. Install it to import sleep.',
        <Widget>[
          _SleepButton(
            label: 'Install Health Connect',
            primary: true,
            onPressed: () => source.installProvider(),
          ),
        ],
      ),
      HealthDataAvailability.providerUpdateRequired => (
        'Update Health Connect to import sleep.',
        <Widget>[
          _SleepButton(
            label: 'Update Health Connect',
            primary: true,
            onPressed: () => source.installProvider(),
          ),
        ],
      ),
      HealthDataAvailability.permissionNeeded => (
        'Not connected. Connect Health Connect to import sleep from Samsung '
            'Health or Google Fit. This asks for sleep only.',
        <Widget>[
          _SleepButton(
            label: 'Connect Health Connect',
            primary: true,
            busy: action.busy,
            onPressed: connectSleep,
          ),
        ],
      ),
      HealthDataAvailability.ready when !sleepGranted => (
        'Sleep access is not allowed. Allow it to import sleep from Health '
            'Connect.',
        <Widget>[
          _SleepButton(
            label: 'Connect Health Connect',
            primary: true,
            busy: action.busy,
            onPressed: connectSleep,
          ),
          _SleepButton(
            label: 'Open Health Connect',
            onPressed: () => source.openProviderSettings(),
          ),
        ],
      ),
      HealthDataAvailability.ready when status.lastSyncAt == null => (
        'Connected. Not synced yet. Tap Sync now to import the last 30 days '
            'of sleep.',
        <Widget>[
          _SleepButton(
            label: 'Sync now',
            primary: true,
            busy: action.busy,
            onPressed: sync,
          ),
        ],
      ),
      HealthDataAvailability.ready when !hasSessions => (
        'No sleep sessions in Health Connect for the last 30 days. Samsung '
            'Health and Google Fit write sleep to Health Connect only when '
            'their sleep sharing is on. Check that, then sync.',
        <Widget>[
          _SleepButton(
            label: 'Sync now',
            primary: true,
            busy: action.busy,
            onPressed: sync,
          ),
          _SleepButton(
            label: 'Open Health Connect',
            onPressed: () => source.openProviderSettings(),
          ),
        ],
      ),
      HealthDataAvailability.ready => (
        'Imported from Health Connect. Sleep is read again on each sync.',
        <Widget>[
          _SleepButton(label: 'Sync now', busy: action.busy, onPressed: sync),
        ],
      ),
    };

    return HealthCard(
      title: 'Sleep from Health Connect',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message, style: text.bodySmall),
          if (status.lastSyncAt != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Last successful sync: ${formatShortDate(status.lastSyncAt!)}.',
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
        ],
      ),
    );
  }
}

class _SleepButton extends StatelessWidget {
  const _SleepButton({
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.primary = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool busy;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final onTap = busy ? null : onPressed;
    return primary
        ? FilledButton(onPressed: onTap, child: Text(label))
        : OutlinedButton(onPressed: onTap, child: Text(label));
  }
}

/// The most recent night with sessions: the main sleep, the naps, stages when
/// the source gave them, and the app that wrote the data.
class _LastNightCard extends StatelessWidget {
  const _LastNightCard({required this.sessions, required this.today});

  /// Newest first, as the repository returns them.
  final List<SleepSession> sessions;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final wake = sessions.first.wakeDate;
    final night = [
      for (final s in sessions)
        if (s.wakeDate == wake) s,
    ];
    final day = SleepDayResolver.resolve(night);
    final main = day.main;
    if (main == null) return const SizedBox.shrink();

    final spec = MetricSpec.of(HealthMetricType.sleepMinutes);
    String minutesOf(SleepSession s) =>
        spec.format(day.minutesById[s.id] ?? s.asleepMinutes);

    return HealthCard(
      title: 'Sleep, ${relativeDayLabel(wake, today)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            spec.format(day.totalMinutes!),
            style: text.titleMedium?.copyWith(fontSize: 24),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Main sleep ${_clock(main.startAt)} to ${_clock(main.endAt)}, '
            '${minutesOf(main)}',
            style: text.bodyMedium,
          ),
          for (final nap in day.naps)
            Text(
              'Nap ${_clock(nap.startAt)} to ${_clock(nap.endAt)}, '
              '${minutesOf(nap)}',
              style: text.bodyMedium,
            ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            day.naps.isEmpty
                ? 'Total is the main sleep.'
                : 'Total is main sleep and naps, each counted once.',
            style: text.bodySmall?.copyWith(color: p.textSecondary),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            main.hasStages
                ? _stagesText(main, spec)
                : 'Stages: not provided by this source.',
            style: text.bodySmall,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'From: ${main.originApp ?? 'unknown app'}',
            style: text.bodySmall?.copyWith(color: p.textSecondary),
          ),
          if (day.duplicates.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              '${day.duplicates.length} overlapping record'
              '${day.duplicates.length == 1 ? '' : 's'} from another source '
              'not counted.',
              style: text.bodySmall?.copyWith(color: p.textSecondary),
            ),
          ],
        ],
      ),
    );
  }

  static String _stagesText(SleepSession s, MetricSpec spec) {
    final stages = s.stageMinutes!;
    final parts = [
      for (final stage in SleepStage.values)
        if ((stages[stage] ?? 0) > 0)
          '${stage.label} ${spec.format(stages[stage]!)}',
    ];
    return parts.isEmpty ? 'Stages: none recorded.' : parts.join(' · ');
  }

  static String _clock(DateTime t) {
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
}
