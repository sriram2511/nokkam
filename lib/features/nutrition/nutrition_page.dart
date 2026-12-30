import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router/app_routes.dart';
import '../../core/theme/app_palette.dart';
import '../shell/nokkam_drawer.dart';
import 'food_library_page.dart';
import 'providers/nutrition_providers.dart';
import 'sheets/meal_entry_sheet.dart';
import 'sheets/targets_sheet.dart';
import 'tabs/day_tab.dart';
import 'tabs/history_tab.dart';

enum _MenuAction { targets, library }

/// Nutrition module: meals by day, targets, history and the food library.
class NutritionPage extends ConsumerStatefulWidget {
  const NutritionPage({super.key});

  @override
  ConsumerState<NutritionPage> createState() => _NutritionPageState();
}

class _NutritionPageState extends ConsumerState<NutritionPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _openDay(DateTime day) {
    ref.read(selectedNutritionDayProvider.notifier).select(day);
    _tabs.animateTo(0);
  }

  void _onMenu(_MenuAction action) {
    switch (action) {
      case _MenuAction.targets:
        showTargetsSheet(context);
      case _MenuAction.library:
        Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => const FoodLibraryPage()),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // Keeps the selected day alive while a tab is off screen.
    ref.listen(selectedNutritionDayProvider, (_, _) {});
    return Scaffold(
      appBar: AppBar(
        title: const Text('Nutrition'),
        shape: Border(bottom: BorderSide(color: p.border)),
        actions: [
          PopupMenuButton<_MenuAction>(
            tooltip: 'More',
            onSelected: _onMenu,
            itemBuilder: (_) => const [
              PopupMenuItem(value: _MenuAction.targets, child: Text('Targets')),
              PopupMenuItem(
                value: _MenuAction.library,
                child: Text('Food library'),
              ),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          labelColor: p.textPrimary,
          unselectedLabelColor: p.textSecondary,
          indicatorColor: p.primary,
          dividerColor: p.border,
          tabs: const [
            Tab(text: 'Day'),
            Tab(text: 'History'),
          ],
        ),
      ),
      drawer: const NokkamDrawer(current: AppRoute.nutrition),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Log meal',
        onPressed: () => showMealEntrySheet(context),
        child: const Icon(Icons.add),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          const DayTab(),
          HistoryTab(onOpenDay: _openDay),
        ],
      ),
    );
  }
}
