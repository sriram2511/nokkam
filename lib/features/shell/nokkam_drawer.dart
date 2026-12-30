import 'package:material_ui/material_ui.dart';

import '../../core/router/app_routes.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import 'nokkam_wordmark.dart';

class NokkamDrawer extends StatelessWidget {
  const NokkamDrawer({super.key, required this.current});

  /// The page currently shown, highlighted in the list.
  final AppRoute current;

  static const _sections = <(String, List<AppRoute>)>[
    ('MAIN', [AppRoute.dashboard]),
    (
      'YOUR LIFE',
      [
        AppRoute.health,
        AppRoute.nutrition,
        AppRoute.learning,
        AppRoute.discipline,
        AppRoute.digitalWellbeing,
      ],
    ),
    ('YOUR PROGRESS', [AppRoute.insights, AppRoute.aiAssistant]),
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;

    return Drawer(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xl,
                AppSpacing.xl,
                AppSpacing.xl,
                AppSpacing.lg,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const NokkamWordmark(size: 20),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Purpose. Progress. Perspective.',
                    style: text.bodySmall,
                  ),
                ],
              ),
            ),
            Divider(color: p.border),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                children: [
                  for (final (title, routes) in _sections) ...[
                    _SectionLabel(title),
                    for (final r in routes)
                      _DrawerItem(route: r, selected: r == current),
                  ],
                ],
              ),
            ),
            Divider(color: p.border),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: _DrawerItem(
                route: AppRoute.settings,
                selected: current == AppRoute.settings,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      child: Text(title, style: Theme.of(context).textTheme.labelSmall),
    );
  }
}

class _DrawerItem extends StatelessWidget {
  const _DrawerItem({required this.route, required this.selected});

  final AppRoute route;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = selected ? p.primary : p.textPrimary;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: selected ? p.muted : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          onTap: () {
            if (selected) {
              Navigator.of(context).pop(); // Just close the drawer.
            } else {
              AppNavigator.open(context, route);
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.md,
            ),
            child: Row(
              children: [
                Icon(route.icon, size: 20, color: color),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    route.label,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: color,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
