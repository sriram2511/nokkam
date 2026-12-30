import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/router/app_routes.dart';
import 'core/theme/app_theme.dart';
import 'data/providers.dart';
import 'domain/models/app_theme_mode.dart';

class NokkamApp extends ConsumerWidget {
  const NokkamApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Follows the system until the saved preference has loaded.
    final mode = ref.watch(themeModeProvider).value ?? AppThemeMode.system;

    // Health Connect's "view permission usage" entry starts the app on the
    // privacy page. Any other launch starts on the dashboard.
    final launchRoute = PlatformDispatcher.instance.defaultRouteName;
    final initial = launchRoute == AppRoute.healthPrivacy.path
        ? AppRoute.healthPrivacy.path
        : AppRoute.dashboard.path;

    return MaterialApp(
      title: 'NOKKAM',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: switch (mode) {
        AppThemeMode.system => ThemeMode.system,
        AppThemeMode.light => ThemeMode.light,
        AppThemeMode.dark => ThemeMode.dark,
      },
      initialRoute: initial,
      onGenerateRoute: onGenerateAppRoute,
    );
  }
}
