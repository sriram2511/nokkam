import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/providers.dart';
import '../../../domain/models/health_metric.dart';
import '../../../domain/services/daily_aggregator.dart';
import '../../../domain/services/trend_calculator.dart';
import '../../dashboard/providers/dashboard_providers.dart';
import '../../dashboard/widgets/dashboard_primitives.dart';
import '../../shared/sheet_utils.dart';
import '../../../shared/charts/trend_chart.dart';
import '../health_metric_spec.dart';
import '../providers/health_providers.dart';
import '../sheets/metric_entry_sheet.dart';
import 'health_common.dart';

/// Latest value, trend chart and history for one metric type. Used by the
/// Body, Activity and Sleep tabs.
class MetricPanel extends ConsumerStatefulWidget {
  const MetricPanel({super.key, required this.type});

  final HealthMetricType type;

  @override
  ConsumerState<MetricPanel> createState() => _MetricPanelState();
}

class _MetricPanelState extends ConsumerState<MetricPanel> {
  static const _pageSize = 10;

  int _range = 0;
  int _shown = _pageSize;

  HealthMetricType get _type => widget.type;
  MetricSpec get _spec => MetricSpec.of(_type);
  bool get _isDaily => _type.isDailyTotal;

  @override
  void didUpdateWidget(covariant MetricPanel old) {
    super.didUpdateWidget(old);
    if (old.type != widget.type) {
      _range = 0;
      _shown = _pageSize;
    }
  }

  String _format(double v) => _spec.format(
    v,
    unit: _type == HealthMetricType.weight
        ? ref.read(weightDisplayUnitProvider).label
        : null,
  );

  List<String> get _rangeLabels =>
      _isDaily ? const ['Daily', 'Weekly'] : const ['30 days', '90 days'];

  List<TrendPoint> _points(List<DailyValue> series, DateTime today) {
    if (_isDaily) {
      return _range == 0
          ? TrendCalculator.lastDays(series, today, 14)
          : TrendCalculator.lastWeeks(series, today, 8);
    }
    return TrendCalculator.lastDays(series, today, _range == 0 ? 30 : 90);
  }

  @override
  Widget build(BuildContext context) {
    final records = ref.watch(healthMetricsProvider(_type));
    final series = ref.watch(dailySeriesProvider(_type));
    final today = ref.watch(todayProvider);

    void log() => showMetricEntrySheet(context, _type);
    void retry() => ref.invalidate(healthMetricsProvider(_type));

    return AsyncSection<List<HealthMetric>>(
      value: records,
      onRetry: retry,
      loadingHeight: 160,
      builder: (list) {
        if (list.isEmpty) {
          return HealthCard(
            title: _spec.title,
            child: EmptyHint(
              message: 'No ${_spec.title.toLowerCase()} logged yet.',
              actionLabel: 'Log ${_spec.title.toLowerCase()}',
              onAction: log,
            ),
          );
        }
        final days = series.value ?? const <DailyValue>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _latestCard(days, today, log),
            const SizedBox(height: AppSpacing.md),
            _trendCard(days, today),
            const SizedBox(height: AppSpacing.md),
            _historyCard(list, days, today),
          ],
        );
      },
    );
  }

  Widget _latestCard(List<DailyValue> days, DateTime today, VoidCallback log) {
    final text = Theme.of(context).textTheme;
    final latest = days.lastOrNull;
    final comparison = TrendCalculator.compare(days, today);

    return HealthCard(
      title: _spec.title,
      actionLabel: 'Log',
      onAction: log,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (latest != null)
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  _format(latest.value),
                  style: text.titleMedium?.copyWith(fontSize: 24),
                ),
                const SizedBox(width: AppSpacing.sm),
                SourceBadge(source: latest.primary.source),
                const Spacer(),
                Text(
                  relativeDayLabel(latest.day, today),
                  style: text.labelMedium,
                ),
              ],
            ),
          if (latest?.alternate != null) ...[
            const SizedBox(height: 2),
            Text(_alternateText(latest!), style: text.bodySmall),
          ],
          const SizedBox(height: AppSpacing.sm),
          Text(_weekText(comparison), style: text.bodySmall),
        ],
      ),
    );
  }

  String _alternateText(DailyValue v) {
    final alt = v.alternate!;
    return '${alt.isManual ? 'Manual' : 'Imported'}: '
        '${_format(v.alternateValue!)}';
  }

  String _weekText(WeekComparison c) {
    final avg = c.currentAverage;
    if (avg == null) return 'No entries in the last 7 days.';
    final days = '${c.currentDays} ${c.currentDays == 1 ? 'entry' : 'entries'}';
    final buffer = StringBuffer('Last 7 days: average ${_format(avg)} ($days)');
    final delta = c.delta;
    if (delta != null) {
      final sign = delta > 0 ? '+' : (delta < 0 ? '-' : '');
      buffer.write('. $sign${_format(delta.abs())} vs the previous 7 days');
    }
    return '$buffer.';
  }

  Widget _trendCard(List<DailyValue> days, DateTime today) {
    final text = Theme.of(context).textTheme;
    final points = _points(days, today);
    final weekly = _isDaily && _range == 1;
    return HealthCard(
      title: 'Trend',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ChoiceRow<int>(
            options: const [0, 1],
            selected: _range,
            labelOf: (i) => _rangeLabels[i],
            onSelected: (i) => setState(() => _range = i),
          ),
          const SizedBox(height: AppSpacing.md),
          TrendChart(
            points: points,
            kind: _isDaily ? TrendChartKind.bar : TrendChartKind.line,
            formatValue: _format,
            semanticLabel: '${_spec.title} trend chart',
          ),
          if (weekly) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Each bar is the average of the days logged in a 7-day period.',
              style: text.bodySmall,
            ),
          ],
        ],
      ),
    );
  }

  Widget _historyCard(
    List<HealthMetric> records,
    List<DailyValue> days,
    DateTime today,
  ) {
    final rows = _isDaily
        ? [
            for (final d in days.reversed)
              _HistoryRow(
                primary: d.primary,
                valueText: _format(d.value),
                altText: d.alternate == null ? null : _alternateText(d),
                editable: [d.primary, d.alternate]
                    .whereType<HealthMetric>()
                    .where((m) => m.isManual)
                    .firstOrNull,
              ),
          ]
        : [
            for (final m in records)
              _HistoryRow(
                primary: m,
                valueText: _spec.formatRecord(m),
                editable: m.isManual ? m : null,
              ),
          ];
    final visible = rows.take(_shown).toList();

    return HealthCard(
      title: 'History',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final row in visible)
            _HistoryTile(
              row: row,
              today: today,
              onEdit: row.editable == null
                  ? null
                  : () => showMetricEntrySheet(
                      context,
                      _type,
                      initial: row.editable,
                    ),
              onDelete: row.editable == null
                  ? null
                  : () => _delete(row.editable!, today),
            ),
          if (rows.length > _shown)
            TextButton(
              onPressed: () => setState(() => _shown += 20),
              child: const Text('Show more'),
            ),
        ],
      ),
    );
  }

  Future<void> _delete(HealthMetric m, DateTime today) async {
    final ok = await confirmDestructive(
      context,
      title: 'Delete entry?',
      message:
          '${_spec.formatRecord(m)} on '
          '${formatShortDate(m.measuredAt, today: today)} will be removed.',
      confirmLabel: 'Delete',
    );
    if (!ok || !mounted) return;
    await runGuarded(
      context,
      () => ref.read(healthRepositoryProvider).deleteMetric(m.id),
    );
  }
}

class _HistoryRow {
  const _HistoryRow({
    required this.primary,
    required this.valueText,
    required this.editable,
    this.altText,
  });

  final HealthMetric primary;
  final String valueText;
  final String? altText;

  /// The manual record that can be edited or deleted. Null for imported data.
  final HealthMetric? editable;
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({
    required this.row,
    required this.today,
    required this.onEdit,
    required this.onDelete,
  });

  final _HistoryRow row;
  final DateTime today;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: onEdit,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppSpacing.md,
                horizontal: AppSpacing.xs,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(row.valueText, style: text.bodyLarge),
                        if (row.altText != null)
                          Text(row.altText!, style: text.bodySmall),
                      ],
                    ),
                  ),
                  SourceBadge(source: row.primary.source),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    relativeDayLabel(row.primary.measuredAt, today),
                    style: text.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (onDelete != null)
          IconButton(
            tooltip: 'Delete entry',
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline, size: 20),
          )
        else
          const SizedBox(width: 48),
      ],
    );
  }
}
