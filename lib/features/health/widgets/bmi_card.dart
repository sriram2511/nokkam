import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../dashboard/widgets/dashboard_primitives.dart';
import '../providers/health_providers.dart';
import '../sheets/height_sheet.dart';
import '../sheets/metric_entry_sheet.dart';
import '../../../domain/models/health_metric.dart';
import 'health_common.dart';

/// BMI from the stored height and the latest weight.
class BmiCard extends ConsumerWidget {
  const BmiCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final bmi = ref.watch(bmiProvider);
    final height = ref.watch(heightCmProvider);
    final heightCm = height.value;

    void editHeight() => showHeightSheet(context, current: heightCm);

    return HealthCard(
      title: 'BMI',
      actionLabel: heightCm == null ? null : 'Edit height',
      onAction: editHeight,
      child: AsyncSection(
        value: bmi,
        loadingHeight: 56,
        builder: (result) {
          if (result == null) {
            return heightCm == null
                ? EmptyHint(
                    message: 'Add your height to see your BMI.',
                    actionLabel: 'Set height',
                    onAction: editHeight,
                  )
                : EmptyHint(
                    message: 'Log your weight to see your BMI.',
                    actionLabel: 'Log weight',
                    onAction: () =>
                        showMetricEntrySheet(context, HealthMetricType.weight),
                  );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    result.value.toStringAsFixed(1),
                    style: text.titleMedium?.copyWith(fontSize: 24),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    'Range: ${result.band.rangeLabel}',
                    style: text.bodySmall,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Height ${trimDecimal(heightCm!)} cm and your latest weight.',
                style: text.bodySmall,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'BMI is a general figure. It ignores muscle, age and body '
                'type, and is not a diagnosis.',
                style: text.labelMedium,
              ),
            ],
          );
        },
      ),
    );
  }
}
