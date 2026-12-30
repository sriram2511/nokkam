import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router/app_routes.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import '../shell/nokkam_drawer.dart';
import '../shell/nokkam_wordmark.dart';
import '../shell/quick_actions_sheet.dart';
import 'providers/dashboard_providers.dart';
import 'widgets/daily_progress_card.dart';
import 'widgets/greeting_header.dart';
import 'widgets/habits_section.dart';
import 'widgets/health_summary_section.dart';
import 'widgets/nutrition_summary_card.dart';
import 'widgets/priorities_section.dart';
import 'widgets/screen_time_card.dart';

class DashboardPage extends ConsumerStatefulWidget {
  const DashboardPage({super.key});

  @override
  ConsumerState<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends ConsumerState<DashboardPage>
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

  /// Coming back from Android settings (usage access) or from another day:
  /// re-read the day and screen time once. No timers involved.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    ref.read(todayProvider.notifier).sync();
    await ref.read(screenTimeProvider.notifier).refresh();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return Scaffold(
      appBar: AppBar(
        title: const NokkamWordmark(),
        shape: Border(bottom: BorderSide(color: p.border)),
        actions: [
          IconButton(
            tooltip: 'Notifications',
            icon: const Icon(Icons.notifications_none_outlined),
            onPressed: () => AppNavigator.open(context, AppRoute.notifications),
          ),
          IconButton(
            tooltip: 'Profile and settings',
            icon: CircleAvatar(
              radius: 14,
              backgroundColor: p.muted,
              child: Icon(Icons.person_outline, size: 18, color: p.textPrimary),
            ),
            onPressed: () => AppNavigator.open(context, AppRoute.settings),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      drawer: const NokkamDrawer(current: AppRoute.dashboard),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Quick actions',
        onPressed: () => showQuickActions(context),
        child: const Icon(Icons.add),
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.xl,
            AppSpacing.lg,
            96, // Clears the floating action button.
          ),
          children: const [
            GreetingHeader(),
            SizedBox(height: AppSpacing.xl),
            DailyProgressCard(),
            SizedBox(height: AppSpacing.lg),
            PrioritiesSection(),
            SizedBox(height: AppSpacing.lg),
            HabitsSection(),
            SizedBox(height: AppSpacing.lg),
            HealthSummarySection(),
            SizedBox(height: AppSpacing.lg),
            NutritionSummaryCard(),
            SizedBox(height: AppSpacing.lg),
            ScreenTimeCard(),
          ],
        ),
      ),
    );
  }
}
