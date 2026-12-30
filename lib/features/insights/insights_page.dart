import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router/app_routes.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import '../../domain/models/insights.dart';
import '../../shared/charts/trend_chart.dart';
import '../dashboard/providers/dashboard_providers.dart';
import '../dashboard/widgets/dashboard_primitives.dart';
import '../health/widgets/health_common.dart';
import '../shell/nokkam_drawer.dart';
import 'providers/insights_providers.dart';
import 'widgets/insights_widgets.dart';

/// Personal progress across Health, Nutrition, Learning, Discipline and
/// Digital Wellbeing. Read-only: every figure comes from stored data.
class InsightsPage extends ConsumerStatefulWidget {
  const InsightsPage({super.key});

  @override
  ConsumerState<InsightsPage> createState() => _InsightsPageState();
}

class _InsightsPageState extends ConsumerState<InsightsPage>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    ref.read(todayProvider.notifier).sync();
    ref.invalidate(insightsReportProvider);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final report = ref.watch(insightsReportProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Insights'),
        shape: Border(bottom: BorderSide(color: p.border)),
      ),
      drawer: const NokkamDrawer(current: AppRoute.insights),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(insightsReportProvider);
          await ref.read(insightsReportProvider.future);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            const InsightsRangeBar(),
            const SizedBox(height: AppSpacing.lg),
            AsyncSection<InsightsReport>(
              value: report,
              loadingHeight: 200,
              onRetry: () => ref.invalidate(insightsReportProvider),
              builder: (r) => _Report(report: r),
            ),
          ],
        ),
      ),
    );
  }
}

class _Report extends StatelessWidget {
  const _Report({required this.report});

  final InsightsReport report;

  @override
  Widget build(BuildContext context) {
    final range = report.range;

    if (!report.hasAnyData) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HealthCard(
            title: 'Nothing recorded',
            child: EmptyHint(
              message:
                  'There is no data in this period. Log habits, health '
                  'records, meals, reading or screen time and your '
                  'progress will appear here.',
            ),
          ),
          SizedBox(height: AppSpacing.md),
          InsightsFooter(),
        ],
      );
    }

    final sections = <Widget>[
      HighlightsCard(items: report.insights),
      MetricCard(
        title: 'Habits',
        report: report.habits,
        range: range,
        chartKind: TrendChartKind.bar,
        headlineLabel: 'of scheduled habit days completed',
      ),
      MetricCard(
        title: 'Reading',
        report: report.reading,
        range: range,
        chartKind: TrendChartKind.bar,
        headlineLabel:
            '${report.reading.currentDays} reading '
            '${report.reading.currentDays == 1 ? 'day' : 'days'}, '
            'counting days without reading',
      ),
      MetricCard(
        title: 'Sleep',
        report: report.sleep,
        range: range,
        chartKind: TrendChartKind.line,
        headlineLabel: 'average, nights with a record only',
        footnote:
            'Shown without a better or worse label, because no sleep '
            'target is set.',
      ),
      MetricCard(
        title: 'Activity',
        report: report.steps,
        range: range,
        chartKind: TrendChartKind.bar,
        headlineLabel: 'average, days with a record only',
        extras: [WorkoutLine(summary: report.workouts)],
      ),
      MetricCard(
        title: 'Nutrition',
        report: report.calories,
        range: range,
        chartKind: TrendChartKind.bar,
        headlineLabel: 'average, days with calories logged',
        extras: [
          SubMetric(label: 'Meal logging', report: report.nutritionLogging),
          SubMetric(
            label: 'Calorie target (within 10%)',
            report: report.calorieAdherence,
          ),
        ],
      ),
      MetricCard(
        title: 'Screen time',
        report: report.screenTime,
        range: range,
        chartKind: TrendChartKind.bar,
        headlineLabel: 'average, days with stored usage only',
      ),
      WeightCard(report: report.weight, range: range),
      MilestonesCard(milestones: report.milestones),
      const InsightsFooter(),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < sections.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.md),
          sections[i],
        ],
      ],
    );
  }
}
