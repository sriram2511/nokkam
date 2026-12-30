import 'package:material_ui/material_ui.dart';

import '../../core/router/app_routes.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import '../shell/nokkam_drawer.dart';
import 'habit_form_sheet.dart';
import 'priority_form_sheet.dart';
import 'sheets/goal_sheets.dart';
import 'sheets/routine_form_sheet.dart';
import 'tabs/goals_tab.dart';
import 'tabs/habits_tab.dart';
import 'tabs/insights_tab.dart';
import 'tabs/priorities_tab.dart';
import 'tabs/routines_tab.dart';
import 'tabs/today_tab.dart';

enum DisciplineSection {
  today('Today'),
  habits('Habits'),
  routines('Routines'),
  priorities('Priorities'),
  goals('Goals'),
  insights('Insights');

  const DisciplineSection(this.label);
  final String label;
}

/// Discipline module: a daily checklist first, then habits, routines,
/// priorities, goals and insights.
class DisciplinePage extends StatefulWidget {
  const DisciplinePage({
    super.key,
    this.initialSection = DisciplineSection.today,
  });

  final DisciplineSection initialSection;

  @override
  State<DisciplinePage> createState() => _DisciplinePageState();
}

class _DisciplinePageState extends State<DisciplinePage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: DisciplineSection.values.length,
    vsync: this,
    initialIndex: widget.initialSection.index,
  );

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  DisciplineSection get _section => DisciplineSection.values[_tabs.index];

  void _add(BuildContext context) {
    switch (_section) {
      case DisciplineSection.today:
        _showAddMenu(context);
      case DisciplineSection.habits:
        showHabitFormSheet(context);
      case DisciplineSection.routines:
        showRoutineFormSheet(context);
      case DisciplineSection.priorities:
        showPriorityFormSheet(context);
      case DisciplineSection.goals:
        showGoalFormSheet(context);
      case DisciplineSection.insights:
        break;
    }
  }

  String get _fabTooltip => switch (_section) {
    DisciplineSection.today => 'Add',
    DisciplineSection.habits => 'Add habit',
    DisciplineSection.routines => 'Add routine',
    DisciplineSection.priorities => 'Add priority',
    DisciplineSection.goals => 'Add goal',
    DisciplineSection.insights => '',
  };

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Discipline'),
        shape: Border(bottom: BorderSide(color: p.border)),
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: p.textPrimary,
          unselectedLabelColor: p.textSecondary,
          indicatorColor: p.primary,
          dividerColor: p.border,
          tabs: [for (final s in DisciplineSection.values) Tab(text: s.label)],
        ),
      ),
      drawer: const NokkamDrawer(current: AppRoute.discipline),
      floatingActionButton: AnimatedBuilder(
        animation: _tabs,
        builder: (context, _) => _section == DisciplineSection.insights
            ? const SizedBox.shrink()
            : FloatingActionButton(
                tooltip: _fabTooltip,
                onPressed: () => _add(context),
                child: const Icon(Icons.add),
              ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: const [
          TodayTab(),
          HabitsTab(),
          RoutinesTab(),
          PrioritiesTab(),
          GoalsTab(),
          InsightsTab(),
        ],
      ),
    );
  }
}

void _showAddMenu(BuildContext context) {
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
                'Add',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            ListTile(
              leading: Icon(Icons.repeat, color: context.palette.textPrimary),
              title: const Text('Habit'),
              onTap: () => run(() => showHabitFormSheet(context)),
            ),
            ListTile(
              leading: Icon(
                Icons.task_alt_outlined,
                color: context.palette.textPrimary,
              ),
              title: const Text('Priority'),
              onTap: () => run(() => showPriorityFormSheet(context)),
            ),
            ListTile(
              leading: Icon(
                Icons.checklist_outlined,
                color: context.palette.textPrimary,
              ),
              title: const Text('Routine'),
              onTap: () => run(() => showRoutineFormSheet(context)),
            ),
            ListTile(
              leading: Icon(
                Icons.flag_outlined,
                color: context.palette.textPrimary,
              ),
              title: const Text('Goal'),
              onTap: () => run(() => showGoalFormSheet(context)),
            ),
          ],
        ),
      );
    },
  );
}
