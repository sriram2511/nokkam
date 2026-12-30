import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router/app_routes.dart';
import '../../core/theme/app_tokens.dart';
import '../../domain/models/app_theme_mode.dart';
import '../../domain/models/user_preferences.dart';
import '../../data/providers.dart';
import '../shell/nokkam_drawer.dart';
import 'pages/about_page.dart';
import 'pages/appearance_page.dart';
import 'pages/data_page.dart';
import 'pages/goals_page.dart';
import 'pages/integrations_page.dart';
import 'pages/preferences_page.dart';
import 'pages/profile_page.dart';
import 'providers/settings_providers.dart';
import 'widgets/settings_widgets.dart';

/// The Settings start page: a short list of sections. Each one opens its own
/// page.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider).value ?? AppThemeMode.system;
    final name = ref.watch(displayNameProvider).value;
    final units = ref.watch(unitSystemProvider).value ?? UnitSystem.metric;

    void open(Widget page) =>
        Navigator.of(context)
            .push<void>(MaterialPageRoute(builder: (_) => page));

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      drawer: const NokkamDrawer(current: AppRoute.settings),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          SettingsGroup(
            children: [
              _SectionTile(
                icon: Icons.person_outline,
                title: 'Profile',
                subtitle: name ?? 'Name not set',
                onTap: () => open(const ProfilePage()),
              ),
              _SectionTile(
                icon: Icons.palette_outlined,
                title: 'Appearance',
                subtitle: mode.label,
                onTap: () => open(const AppearancePage()),
              ),
              _SectionTile(
                icon: Icons.straighten_outlined,
                title: 'Preferences',
                subtitle: '${units.label} units for new entries',
                onTap: () => open(const PreferencesPage()),
              ),
              _SectionTile(
                icon: Icons.flag_outlined,
                title: 'Goals',
                subtitle: 'Calories, fibre, steps, reading, screen time',
                onTap: () => open(const GoalsPage()),
              ),
              _SectionTile(
                icon: Icons.link_outlined,
                title: 'Integrations',
                subtitle: 'Health Connect, usage access, notifications',
                onTap: () => open(const IntegrationsPage()),
              ),
              _SectionTile(
                icon: Icons.storage_outlined,
                title: 'Data',
                subtitle: 'Export, clear',
                onTap: () => open(const DataPage()),
              ),
              _SectionTile(
                icon: Icons.info_outline,
                title: 'About',
                subtitle: 'Version and privacy',
                onTap: () => open(const AboutPage()),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SectionTile extends StatelessWidget {
  const _SectionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}
