import 'package:material_ui/material_ui.dart';

import '../../core/router/app_routes.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import 'nokkam_drawer.dart';

/// Stand-in for modules that are not built yet. It says so plainly.
class PlaceholderPage extends StatelessWidget {
  const PlaceholderPage({super.key, required this.route});

  final AppRoute route;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;

    return Scaffold(
      appBar: AppBar(title: Text(route.label)),
      drawer: NokkamDrawer(current: route),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(route.icon, size: 40, color: p.textSecondary),
              const SizedBox(height: AppSpacing.lg),
              Text(route.label, style: text.headlineSmall),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Coming soon. This module has not been built yet.',
                style: text.bodyMedium?.copyWith(color: p.textSecondary),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
