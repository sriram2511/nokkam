import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/health_metric.dart';
import '../widgets/bmi_card.dart';
import '../widgets/health_common.dart';
import '../widgets/metric_panel.dart';
import 'tab_scroll.dart';

/// Weight, body fat and BMI.
class BodyTab extends ConsumerStatefulWidget {
  const BodyTab({super.key});

  @override
  ConsumerState<BodyTab> createState() => _BodyTabState();
}

class _BodyTabState extends ConsumerState<BodyTab> {
  HealthMetricType _type = HealthMetricType.weight;

  @override
  Widget build(BuildContext context) {
    return TabScroll(
      children: [
        const BmiCard(),
        ChoiceRow<HealthMetricType>(
          options: const [HealthMetricType.weight, HealthMetricType.bodyFat],
          selected: _type,
          labelOf: (t) => t == HealthMetricType.weight ? 'Weight' : 'Body fat',
          onSelected: (t) => setState(() => _type = t),
        ),
        MetricPanel(type: _type),
      ],
    );
  }
}
