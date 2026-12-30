import 'package:material_ui/material_ui.dart';

import '../../features/ai_assistant/ai_assistant_page.dart';
import '../../features/dashboard/dashboard_page.dart';
import '../../features/discipline/discipline_page.dart';
import '../../features/health/health_page.dart';
import '../../features/health/health_privacy_page.dart';
import '../../features/health/health_section.dart';
import '../../features/insights/insights_page.dart';
import '../../features/learning/learning_page.dart';
import '../../features/nutrition/nutrition_page.dart';
import '../../features/shell/placeholder_page.dart';
import '../../features/settings/settings_page.dart';
import '../../features/wellbeing/wellbeing_page.dart';

/// Every destination in the app. [implemented] is false for modules that only
/// have a placeholder page so far.
enum AppRoute {
  dashboard('/', 'Dashboard', Icons.dashboard_outlined, implemented: true),
  health('/health', 'Health', Icons.monitor_heart_outlined, implemented: true),
  nutrition(
    '/nutrition',
    'Nutrition',
    Icons.restaurant_outlined,
    implemented: true,
  ),
  learning(
    '/learning',
    'Learning',
    Icons.menu_book_outlined,
    implemented: true,
  ),
  discipline(
    '/discipline',
    'Discipline',
    Icons.task_alt_outlined,
    implemented: true,
  ),
  digitalWellbeing(
    '/digital-wellbeing',
    'Digital Wellbeing',
    Icons.timer_outlined,
    implemented: true,
  ),
  insights('/insights', 'Insights', Icons.insights_outlined, implemented: true),
  aiAssistant(
    '/ai-assistant',
    'AI Assistant',
    Icons.auto_awesome_outlined,
    implemented: true,
  ),
  settings('/settings', 'Settings', Icons.settings_outlined, implemented: true),
  notifications(
    '/notifications',
    'Notifications',
    Icons.notifications_none_outlined,
  ),
  quickNote('/quick-note', 'Quick note', Icons.edit_note_outlined),
  healthPrivacy(
    '/health-privacy',
    'Health Connect privacy',
    Icons.privacy_tip_outlined,
    implemented: true,
  );

  const AppRoute(this.path, this.label, this.icon, {this.implemented = false});

  final String path;
  final String label;
  final IconData icon;
  final bool implemented;

  static AppRoute? fromPath(String? path) {
    for (final r in values) {
      if (r.path == path) return r;
    }
    return null;
  }
}

Route<dynamic>? onGenerateAppRoute(RouteSettings settings) {
  final route = AppRoute.fromPath(settings.name);
  if (route == null) return null;
  final Widget page = switch (route) {
    AppRoute.dashboard => const DashboardPage(),
    AppRoute.health => HealthPage(
      initialSection: settings.arguments is HealthSection
          ? settings.arguments! as HealthSection
          : HealthSection.overview,
    ),
    AppRoute.nutrition => const NutritionPage(),
    AppRoute.learning => const LearningPage(),
    AppRoute.discipline => const DisciplinePage(),
    AppRoute.digitalWellbeing => const WellbeingPage(),
    AppRoute.insights => const InsightsPage(),
    AppRoute.aiAssistant => const AiAssistantPage(),
    AppRoute.settings => const SettingsPage(),
    AppRoute.healthPrivacy => const HealthPrivacyPage(),
    _ => PlaceholderPage(route: route),
  };
  return MaterialPageRoute<void>(settings: settings, builder: (_) => page);
}

abstract final class AppNavigator {
  /// Opens a top-level destination. The dashboard stays at the bottom of the
  /// stack, so Back always returns to it and destinations never pile up.
  ///
  /// [arguments] is passed to the destination, for example a HealthSection.
  static void open(BuildContext context, AppRoute route, {Object? arguments}) {
    final navigator = Navigator.of(context);
    if (route == AppRoute.dashboard) {
      navigator.popUntil((r) => r.isFirst);
      return;
    }
    navigator.pushNamedAndRemoveUntil(
      route.path,
      (r) => r.isFirst,
      arguments: arguments,
    );
  }
}
