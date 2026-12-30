import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../domain/models/usage_history.dart';
import '../../../domain/services/usage_insights.dart';
import '../../../shared/charts/labeled_bar_chart.dart';
import '../../dashboard/providers/dashboard_providers.dart';
import '../../dashboard/widgets/dashboard_primitives.dart';
import '../../health/widgets/health_common.dart';
import '../providers/wellbeing_providers.dart';
import '../widgets/wellbeing_common.dart';

enum HistoryView {
  days7('7 days'),
  days30('30 days'),
  weeks('Weeks'),
  months('Months');

  const HistoryView(this.label);
  final String label;
}

const _weekdayInitials = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

/// Daily, weekly and monthly usage from stored snapshots, plus app-by-app
/// comparison. Days with no stored data are shown as gaps, never as zero.
class WellbeingHistoryTab extends ConsumerStatefulWidget {
  const WellbeingHistoryTab({super.key});

  @override
  ConsumerState<WellbeingHistoryTab> createState() =>
      _WellbeingHistoryTabState();
}

class _WellbeingHistoryTabState extends ConsumerState<WellbeingHistoryTab> {
  HistoryView _view = HistoryView.days7;

  @override
  Widget build(BuildContext context) {
    final days = ref.watch(usageHistoryDaysProvider);
    final start = ref.watch(usageHistoryStartProvider).value;
    final today = ref.watch(todayProvider);

    return WellbeingScroll(
      children: [
        AsyncSection<List<UsageDay>>(
          value: days,
          loadingHeight: 160,
          onRetry: () => ref.invalidate(usageHistoryDaysProvider),
          builder: (stored) {
            if (stored.isEmpty) {
              return const HealthCard(
                title: 'History',
                child: EmptyHint(
                  message:
                      'No history yet. Open the Today tab after granting '
                      'usage access and NOKKAM will start saving daily '
                      'totals on this device.',
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ViewPicker(
                  value: _view,
                  onChanged: (v) => setState(() => _view = v),
                ),
                const SizedBox(height: AppSpacing.md),
                _TrendCard(view: _view, days: stored, today: today),
                const SizedBox(height: AppSpacing.md),
                _ComparisonCard(view: _view, days: stored, today: today),
                const SizedBox(height: AppSpacing.md),
                HealthCard(
                  child: InfoNote(
                    start == null
                        ? 'History starts today.'
                        : 'History starts on '
                              '${formatShortDate(start, today: today)}. '
                              'Days before that are not available, and days '
                              'NOKKAM did not read are left blank rather than '
                              'estimated. Android only keeps detailed usage '
                              'for about a week.',
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ViewPicker extends StatelessWidget {
  const _ViewPicker({required this.value, required this.onChanged});

  final HistoryView value;
  final ValueChanged<HistoryView> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppSpacing.sm,
      children: [
        for (final v in HistoryView.values)
          ChoiceChip(
            label: Text(v.label),
            selected: v == value,
            onSelected: (_) => onChanged(v),
          ),
      ],
    );
  }
}

/// Date ranges for a view: the period shown and the one before it.
({DateTime from, DateTime to, DateTime prevFrom, DateTime prevTo}) viewRanges(
  HistoryView view,
  DateTime today,
) {
  switch (view) {
    case HistoryView.days7:
      return (
        from: addDays(today, -6),
        to: today,
        prevFrom: addDays(today, -13),
        prevTo: addDays(today, -7),
      );
    case HistoryView.days30:
      return (
        from: addDays(today, -29),
        to: today,
        prevFrom: addDays(today, -59),
        prevTo: addDays(today, -30),
      );
    case HistoryView.weeks:
      final monday = mondayOf(today);
      return (
        from: monday,
        to: today,
        prevFrom: addDays(monday, -7),
        prevTo: addDays(monday, -1),
      );
    case HistoryView.months:
      final first = DateTime(today.year, today.month, 1);
      return (
        from: first,
        to: today,
        prevFrom: DateTime(today.year, today.month - 1, 1),
        prevTo: addDays(first, -1),
      );
  }
}

String _periodName(HistoryView v) => switch (v) {
  HistoryView.days7 => 'the previous 7 days',
  HistoryView.days30 => 'the previous 30 days',
  HistoryView.weeks => 'last week',
  HistoryView.months => 'last month',
};

class _TrendCard extends StatelessWidget {
  const _TrendCard({
    required this.view,
    required this.days,
    required this.today,
  });

  final HistoryView view;
  final List<UsageDay> days;
  final DateTime today;

  List<ChartBar> _bars() {
    switch (view) {
      case HistoryView.days7:
      case HistoryView.days30:
        final r = viewRanges(view, today);
        final series = dailySeries(days, r.from, r.to);
        return [
          for (final p in series)
            ChartBar(
              label: view == HistoryView.days7
                  ? _weekdayInitials[p.day.weekday - 1]
                  : (p.day.day % 5 == 0 || p.day == today
                        ? '${p.day.day}'
                        : ''),
              value: p.total,
              caption: p.total == null
                  ? null
                  : '${formatShortDate(p.day)} ${formatDuration(p.total!)}',
              highlight: p.day == today,
            ),
        ];
      case HistoryView.weeks:
        final series = weeklySeries(days, today);
        return [
          for (var i = 0; i < series.length; i++)
            ChartBar(
              label: '${series[i].start.day}/${series[i].start.month}',
              value: series[i].averagePerDay,
              caption: series[i].averagePerDay == null
                  ? null
                  : 'Week of ${formatShortDate(series[i].start)}, '
                        '${formatDuration(series[i].averagePerDay!)} a day',
              highlight: i == series.length - 1,
            ),
        ];
      case HistoryView.months:
        final series = monthlySeries(days, today);
        return [
          for (var i = 0; i < series.length; i++)
            ChartBar(
              label: formatShortDate(series[i].start).split(' ').last,
              value: series[i].averagePerDay,
              caption: series[i].averagePerDay == null
                  ? null
                  : '${formatDuration(series[i].averagePerDay!)} a day',
              highlight: i == series.length - 1,
            ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final r = viewRanges(view, today);
    final inRange = days
        .where((d) => !d.day.isBefore(r.from) && !d.day.isAfter(r.to))
        .toList();
    final period = view == HistoryView.weeks || view == HistoryView.months
        ? null
        : inRange;
    Duration? average;
    int? counted;
    if (period != null && period.isNotEmpty) {
      final total = period.fold(Duration.zero, (s, d) => s + d.total);
      average = total ~/ period.length;
      counted = period.length;
    }
    final perUnit = view == HistoryView.weeks
        ? 'Average per day, by week (Monday to Sunday)'
        : view == HistoryView.months
        ? 'Average per day, by month'
        : 'Foreground app time per day';

    return HealthCard(
      title: 'Usage',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(perUnit, style: text.bodySmall),
          const SizedBox(height: AppSpacing.md),
          BarChart(bars: _bars()),
          if (average != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              'Average ${formatDuration(average)} a day over '
              '$counted ${counted == 1 ? 'day' : 'days'} with data',
              style: text.bodyMedium,
            ),
          ],
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Faint dashes are days with no stored data, not zero usage.',
            style: text.bodySmall?.copyWith(color: p.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _ComparisonCard extends StatelessWidget {
  const _ComparisonCard({
    required this.view,
    required this.days,
    required this.today,
  });

  final HistoryView view;
  final List<UsageDay> days;
  final DateTime today;

  String _change(AppComparison c) {
    final change = c.change;
    if (change == null) return 'No earlier data';
    if (change.abs() < const Duration(minutes: 1)) return 'About the same';
    final sign = change.isNegative ? '-' : '+';
    return '$sign${formatDuration(change.abs())} a day';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final r = viewRanges(view, today);
    final apps = compareApps(
      days,
      from: r.from,
      to: r.to,
      previousFrom: r.prevFrom,
      previousTo: r.prevTo,
    ).take(8).toList();

    return HealthCard(
      title: 'Apps compared',
      child: apps.isEmpty
          ? const EmptyHint(message: 'No app usage stored for this period.')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Average per day, against ${_periodName(view)}.',
                  style: text.bodySmall?.copyWith(color: p.textSecondary),
                ),
                const SizedBox(height: AppSpacing.md),
                for (final a in apps)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.md),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                a.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.bodyMedium,
                              ),
                              Text(_change(a), style: text.bodySmall),
                            ],
                          ),
                        ),
                        Text(formatDuration(a.current), style: text.titleSmall),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
