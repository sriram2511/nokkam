import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/providers.dart';
import '../providers/dashboard_providers.dart';

class GreetingHeader extends ConsumerWidget {
  const GreetingHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    // Watching the day rebuilds this after midnight; the clock gives the hour.
    final today = ref.watch(todayProvider);
    final now = ref.read(clockProvider)();
    final greeting = Greeting.forTime(now);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(formatLongDate(today).toUpperCase(), style: text.labelSmall),
        const SizedBox(height: AppSpacing.sm),
        Text(greeting.title, style: text.headlineSmall),
        const SizedBox(height: AppSpacing.xs),
        Text(
          greeting.subtitle,
          style: text.bodyLarge?.copyWith(color: context.palette.textSecondary),
        ),
      ],
    );
  }
}
