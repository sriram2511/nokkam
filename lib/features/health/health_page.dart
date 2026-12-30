import 'package:material_ui/material_ui.dart';

import '../../core/router/app_routes.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import '../../domain/models/health_metric.dart';
import '../shell/nokkam_drawer.dart';
import 'health_metric_spec.dart';
import 'health_section.dart';
import 'sheets/metric_entry_sheet.dart';
import 'sheets/workout_sheet.dart';
import 'tabs/activity_tab.dart';
import 'tabs/body_tab.dart';
import 'tabs/overview_tab.dart';
import 'tabs/sleep_tab.dart';
import 'tabs/workouts_tab.dart';

/// Health module: overview, body measurements, activity, sleep and workouts.
class HealthPage extends StatefulWidget {
  const HealthPage({super.key, this.initialSection = HealthSection.overview});

  final HealthSection initialSection;

  @override
  State<HealthPage> createState() => _HealthPageState();
}

class _HealthPageState extends State<HealthPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: HealthSection.values.length,
    vsync: this,
    initialIndex: widget.initialSection.index,
  );

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _open(HealthSection section) => _tabs.animateTo(section.index);

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Health'),
        shape: Border(bottom: BorderSide(color: p.border)),
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: p.textPrimary,
          unselectedLabelColor: p.textSecondary,
          indicatorColor: p.primary,
          dividerColor: p.border,
          tabs: [for (final s in HealthSection.values) Tab(text: s.label)],
        ),
      ),
      drawer: const NokkamDrawer(current: AppRoute.health),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Log health data',
        onPressed: () => _showLogMenu(context),
        child: const Icon(Icons.add),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          OverviewTab(onOpen: _open),
          const BodyTab(),
          const ActivityTab(),
          const SleepTab(),
          const WorkoutsTab(),
        ],
      ),
    );
  }
}

const _logTypes = [
  HealthMetricType.weight,
  HealthMetricType.bodyFat,
  HealthMetricType.steps,
  HealthMetricType.distance,
  HealthMetricType.activeMinutes,
  HealthMetricType.caloriesBurned,
  HealthMetricType.sleepMinutes,
];

void _showLogMenu(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    builder: (sheetContext) {
      void run(VoidCallback action) {
        Navigator.of(sheetContext).pop();
        if (context.mounted) action();
      }

      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                AppSpacing.sm,
              ),
              child: Text(
                'Log health data',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final type in _logTypes)
              ListTile(
                leading: Icon(
                  MetricSpec.of(type).icon,
                  color: context.palette.textPrimary,
                ),
                title: Text(MetricSpec.of(type).title),
                onTap: () => run(() => showMetricEntrySheet(context, type)),
              ),
            ListTile(
              leading: Icon(
                Icons.fitness_center_outlined,
                color: context.palette.textPrimary,
              ),
              title: const Text('Workout'),
              onTap: () => run(() => showWorkoutSheet(context)),
            ),
          ],
        ),
      );
    },
  );
}
