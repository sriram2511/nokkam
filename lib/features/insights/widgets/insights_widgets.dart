import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../domain/models/insights.dart';
import '../../../domain/models/insights_range.dart';
import '../../../domain/services/insights_format.dart';
import '../../../core/utils/date_utils.dart';
import '../../../shared/charts/trend_chart.dart';
import '../../dashboard/providers/dashboard_providers.dart';
import '../../health/widgets/health_common.dart';
import '../../wellbeing/widgets/wellbeing_common.dart';
import '../providers/insights_providers.dart';

/// Week, Month, 3 months and Custom, with the two periods being compared.
class InsightsRangeBar extends ConsumerWidget {
  const InsightsRangeBar({super.key});

  Future<void> _pickCustom(BuildContext context, WidgetRef ref) async {
    final today = ref.read(todayProvider);
    final selection = ref.read(insightsSelectionProvider);
    final messenger = ScaffoldMessenger.of(context);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(today.year - 5),
      lastDate: today,
      initialDateRange: DateTimeRange(
        start: selection.customFrom ?? addDays(today, -29),
        end: selection.customTo ?? today,
      ),
      helpText: 'Up to 12 months',
    );
    if (picked == null) return;
    try {
      ref
          .read(insightsSelectionProvider.notifier)
          .selectCustom(picked.start, picked.end);
    } on ArgumentError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('${e.message}')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final selection = ref.watch(insightsSelectionProvider);
    final range = ref.watch(insightsRangeProvider);
    final today = ref.watch(todayProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          children: [
            for (final preset in InsightsPreset.values)
              ChoiceChip(
                label: Text(preset.label),
                selected: selection.preset == preset,
                onSelected: (_) {
                  if (preset == InsightsPreset.custom) {
                    _pickCustom(context, ref);
                  } else {
                    ref
                        .read(insightsSelectionProvider.notifier)
                        .selectPreset(preset);
                  }
                },
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Text.rich(
          TextSpan(
            style: text.bodySmall?.copyWith(color: p.textSecondary),
            children: [
              const TextSpan(text: 'Showing '),
              TextSpan(
                text: formatPeriod(range.current, today),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const TextSpan(text: ' and comparing with '),
              TextSpan(
                text: formatPeriod(range.previous, today),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const TextSpan(text: '.'),
            ],
          ),
        ),
      ],
    );
  }
}

/// How the change since the previous period reads. A verdict word always
/// accompanies the colour.
class ComparisonLine extends StatelessWidget {
  const ComparisonLine({super.key, required this.report});

  final MetricReport report;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final style = Theme.of(context).textTheme.bodySmall;
    final c = report.comparison;
    final current = report.current;

    if (current == null) return const SizedBox.shrink();
    if (c == null) {
      return Text(
        'No comparison: the previous period has ${report.previousDays} of '
        '${report.minDays} days with data needed.',
        style: style?.copyWith(color: p.textSecondary),
      );
    }

    final (word, color, icon) = switch (c.verdict) {
      ChangeVerdict.improved => ('Improved', p.primary, Icons.trending_up),
      ChangeVerdict.declined => ('Declined', p.danger, Icons.trending_down),
      ChangeVerdict.steady => ('Steady', p.textSecondary, Icons.trending_flat),
      ChangeVerdict.higher => ('Higher', p.textSecondary, Icons.trending_up),
      ChangeVerdict.lower => ('Lower', p.textSecondary, Icons.trending_down),
    };
    final relative = c.relative;
    final change = [
      formatMetricDelta(report.metric, c.delta),
      if (!isPercentMetric(report.metric) && relative != null)
        '${relative < 0 ? '-' : '+'}${(relative.abs() * 100).round()}%',
    ].join(' \u00B7 ');

    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text(
            '$word, $change on the previous period',
            style: style?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

String _gapMessage(MetricReport r) => switch (r.gap) {
  DataGap.none => 'No data in this period.',
  DataGap.tooFew =>
    'Not enough data yet: ${r.currentDays} of ${r.minDays} days needed.',
  null => '',
};

/// A chart for [report]'s current period.
class MetricChart extends ConsumerWidget {
  const MetricChart({
    super.key,
    required this.report,
    required this.kind,
    required this.range,
    required this.label,
  });

  final MetricReport report;
  final TrendChartKind kind;
  final InsightsRange range;
  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    return TrendChart(
      points: report.series,
      kind: kind,
      height: 130,
      semanticLabel: label,
      formatValue: (v) => formatMetricPerDay(report.metric, v),
      pointLabel: (pt) => formatBucketLabel(pt.start, range.bucket, today),
    );
  }
}

/// One metric: headline figure, change on the previous period and a chart.
/// When data is too thin it says so instead of showing a figure.
class MetricCard extends StatelessWidget {
  const MetricCard({
    super.key,
    required this.title,
    required this.report,
    required this.range,
    this.chartKind,
    this.headlineLabel,
    this.footnote,
    this.extras = const [],
  });

  final String title;
  final MetricReport report;
  final InsightsRange range;

  /// Null for metrics shown without a chart.
  final TrendChartKind? chartKind;

  /// Placed after the headline, such as "average".
  final String? headlineLabel;
  final String? footnote;
  final List<Widget> extras;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final current = report.current;
    final kind = chartKind;

    return HealthCard(
      title: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (current == null)
            Text(
              _gapMessage(report),
              style: text.bodyMedium?.copyWith(color: p.textSecondary),
            )
          else ...[
            Text(
              formatMetricPerDay(report.metric, current.value),
              style: text.titleLarge,
            ),
            if (headlineLabel != null)
              Text(
                headlineLabel!,
                style: text.bodySmall?.copyWith(color: p.textSecondary),
              ),
            const SizedBox(height: AppSpacing.xs),
            ComparisonLine(report: report),
          ],
          if (kind != null && report.canChart) ...[
            const SizedBox(height: AppSpacing.md),
            MetricChart(
              report: report,
              kind: kind,
              range: range,
              label: '$title chart',
            ),
          ],
          for (final e in extras) ...[const SizedBox(height: AppSpacing.md), e],
          if (report.note != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              report.note!,
              style: text.bodySmall?.copyWith(color: p.textSecondary),
            ),
          ],
          if (footnote != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              footnote!,
              style: text.bodySmall?.copyWith(color: p.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

/// A secondary figure inside a card, with its own change line.
class SubMetric extends StatelessWidget {
  const SubMetric({super.key, required this.label, required this.report});

  final String label;
  final MetricReport report;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final current = report.current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: text.labelLarge),
        const SizedBox(height: 2),
        if (current == null)
          Text(
            _gapMessage(report),
            style: text.bodySmall?.copyWith(color: p.textSecondary),
          )
        else ...[
          Text(
            formatMetricPerDay(report.metric, current.value),
            style: text.bodyMedium,
          ),
          const SizedBox(height: 2),
          ComparisonLine(report: report),
        ],
      ],
    );
  }
}

/// Weight over the period. It is never labelled good or bad.
class WeightCard extends StatelessWidget {
  const WeightCard({super.key, required this.report, required this.range});

  final WeightReport report;
  final InsightsRange range;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final unit = report.unit.label;
    final change = report.change;

    final String message;
    if (report.entries == 0) {
      message = 'No weight logged in this period.';
    } else if (!report.enough) {
      message =
          'Only ${report.entries} weight logged. Two or more are needed '
          'to show a change.';
    } else {
      message = '';
    }

    return HealthCard(
      title: 'Weight',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (change == null)
            Text(
              message,
              style: text.bodyMedium?.copyWith(color: p.textSecondary),
            )
          else ...[
            Text(
              '${change < 0 ? '-' : '+'}${trimDecimal(change.abs())} $unit',
              style: text.titleLarge,
            ),
            Text(
              '${trimDecimal(report.first!)} to ${trimDecimal(report.last!)} '
              '$unit over this period',
              style: text.bodySmall?.copyWith(color: p.textSecondary),
            ),
          ],
          if (report.canChart && report.enough) ...[
            const SizedBox(height: AppSpacing.md),
            _WeightChart(report: report, range: range),
          ],
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Weight changes are shown without a good or bad label.',
            style: text.bodySmall?.copyWith(color: p.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _WeightChart extends ConsumerWidget {
  const _WeightChart({required this.report, required this.range});

  final WeightReport report;
  final InsightsRange range;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final unit = report.unit.label;
    return TrendChart(
      points: report.series,
      kind: TrendChartKind.line,
      height: 130,
      semanticLabel: 'Weight chart',
      formatValue: (v) => '${trimDecimal(v)} $unit',
      pointLabel: (pt) => formatBucketLabel(pt.start, range.bucket, today),
    );
  }
}

/// Workouts in the period. Counts only, with no comparison.
class WorkoutLine extends StatelessWidget {
  const WorkoutLine({super.key, required this.summary});

  final WorkoutSummary summary;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final String body;
    if (!summary.hasData) {
      body = 'No workouts logged in this period.';
    } else {
      final n = summary.count;
      body =
          '$n ${n == 1 ? 'workout' : 'workouts'} on '
          '${summary.activeDays} ${summary.activeDays == 1 ? 'day' : 'days'}, '
          '${formatDuration(Duration(minutes: summary.minutes))} in total';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Workouts', style: text.labelLarge),
        const SizedBox(height: 2),
        Text(
          body,
          style: text.bodyMedium?.copyWith(
            color: summary.hasData ? null : p.textSecondary,
          ),
        ),
      ],
    );
  }
}

/// Rule-based findings from the figures above. Each one comes from a
/// comparison or a count in the stored data.
class HighlightsCard extends StatelessWidget {
  const HighlightsCard({super.key, required this.items});

  final List<InsightItem> items;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    return HealthCard(
      title: 'Highlights',
      child: items.isEmpty
          ? Text(
              'Nothing to report yet. Highlights need at least '
              '$minDaysForAverage days with data in this period and the one '
              'before it.',
              style: text.bodyMedium?.copyWith(color: p.textSecondary),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const SizedBox(height: AppSpacing.md),
                  _HighlightRow(item: items[i]),
                ],
              ],
            ),
    );
  }
}

class _HighlightRow extends StatelessWidget {
  const _HighlightRow({required this.item});

  final InsightItem item;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final (icon, color) = switch (item.kind) {
      InsightKind.improvement => (Icons.trending_up, p.primary),
      InsightKind.decline => (Icons.trending_down, p.danger),
      InsightKind.consistency => (Icons.event_repeat, p.textSecondary),
      InsightKind.goal => (Icons.flag_outlined, p.textSecondary),
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 18, color: color),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.title, style: text.bodyMedium),
              Text(
                item.detail,
                style: text.bodySmall?.copyWith(color: p.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class MilestonesCard extends StatelessWidget {
  const MilestonesCard({super.key, required this.milestones});

  final List<Milestone> milestones;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    return HealthCard(
      title: 'Milestones',
      child: milestones.isEmpty
          ? Text(
              'No milestones in this period yet.',
              style: text.bodyMedium?.copyWith(color: p.textSecondary),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < milestones.length; i++) ...[
                  if (i > 0) const SizedBox(height: AppSpacing.md),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          Icons.emoji_events_outlined,
                          size: 18,
                          color: p.primary,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(milestones[i].title, style: text.bodyMedium),
                            Text(
                              milestones[i].detail,
                              style: text.bodySmall?.copyWith(
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }
}

/// States what Insights does not do.
class InsightsFooter extends StatelessWidget {
  const InsightsFooter({super.key});

  @override
  Widget build(BuildContext context) {
    return const InfoNote(
      'Each figure stands on its own. NOKKAM does not combine metrics, fill in '
      'missing days or look for links between them. Steps, calories and '
      'screen time leave out today until it ends. Goals are checked against '
      'their current values, because goals keep no history.',
    );
  }
}
