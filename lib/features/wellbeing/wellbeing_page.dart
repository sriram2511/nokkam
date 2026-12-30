import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router/app_routes.dart';
import '../../core/theme/app_palette.dart';
import '../dashboard/providers/dashboard_providers.dart';
import '../shell/nokkam_drawer.dart';
import 'providers/wellbeing_providers.dart';
import 'tabs/alerts_tab.dart';
import 'tabs/goals_tab.dart';
import 'tabs/history_tab.dart';
import 'tabs/today_tab.dart';

enum WellbeingSection {
  today('Today'),
  history('History'),
  goals('Targets'),
  alerts('Alerts');

  const WellbeingSection(this.label);
  final String label;
}

/// Digital Wellbeing: today's usage, history, targets and break alerts.
class WellbeingPage extends ConsumerStatefulWidget {
  const WellbeingPage({
    super.key,
    this.initialSection = WellbeingSection.today,
  });

  final WellbeingSection initialSection;

  @override
  ConsumerState<WellbeingPage> createState() => _WellbeingPageState();
}

class _WellbeingPageState extends ConsumerState<WellbeingPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final TabController _tabs = TabController(
    length: WellbeingSection.values.length,
    vsync: this,
    initialIndex: widget.initialSection.index,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tabs.dispose();
    super.dispose();
  }

  /// Back from Android settings (usage access or notifications): re-read
  /// once. No timers.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    ref.read(todayProvider.notifier).sync();
    ref.read(screenTimeProvider.notifier).refresh();
    ref.invalidate(usageAccessProvider);
    ref.invalidate(notificationAccessProvider);
    ref.invalidate(monitorStatusProvider);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Digital Wellbeing'),
        shape: Border(bottom: BorderSide(color: p.border)),
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: p.textPrimary,
          unselectedLabelColor: p.textSecondary,
          indicatorColor: p.primary,
          dividerColor: p.border,
          tabs: [for (final s in WellbeingSection.values) Tab(text: s.label)],
        ),
      ),
      drawer: const NokkamDrawer(current: AppRoute.digitalWellbeing),
      body: TabBarView(
        controller: _tabs,
        children: const [
          WellbeingTodayTab(),
          WellbeingHistoryTab(),
          WellbeingGoalsTab(),
          WellbeingAlertsTab(),
        ],
      ),
    );
  }
}
