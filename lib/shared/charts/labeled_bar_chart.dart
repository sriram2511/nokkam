import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_palette.dart';

/// One bar in [BarChart].
class ChartBar {
  const ChartBar({
    required this.label,
    required this.value,
    this.caption,
    this.highlight = false,
  });

  final String label;

  /// Null means no data. It draws as an empty slot, not as zero.
  final Duration? value;
  final String? caption;
  final bool highlight;
}

/// Plain vertical bars, scaled to the largest value. Bars with no data are
/// drawn as a faint dash so a gap is never mistaken for zero usage.
class BarChart extends StatelessWidget {
  const BarChart({super.key, required this.bars, this.height = 120});

  final List<ChartBar> bars;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final maxMs = bars.fold<int>(
      0,
      (m, b) =>
          (b.value?.inMilliseconds ?? 0) > m ? b.value!.inMilliseconds : m,
    );
    final dense = bars.length > 10;
    return SizedBox(
      height: height + 22,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final b in bars)
            Expanded(
              child: Semantics(
                label: '${b.label}, ${b.caption ?? 'no data'}',
                excludeSemantics: true,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: dense ? 1 : 4),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Container(
                        height: b.value == null || maxMs == 0
                            ? 2
                            : (height * b.value!.inMilliseconds / maxMs).clamp(
                                2.0,
                                height,
                              ),
                        decoration: BoxDecoration(
                          color: b.value == null
                              ? p.border
                              : (b.highlight
                                    ? p.primary
                                    : p.primary.withValues(alpha: 0.55)),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(height: 4),
                      SizedBox(
                        height: 16,
                        child: Text(
                          b.label,
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          style: text.labelMedium?.copyWith(
                            fontSize: dense ? 9 : 11,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
