import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_palette.dart';
import '../../core/utils/date_utils.dart';
import '../../domain/services/trend_calculator.dart';
import 'chart_painters.dart';

enum TrendChartKind { line, bar }

/// A small, themed chart. Tap or drag to read a value.
class TrendChart extends StatefulWidget {
  const TrendChart({
    super.key,
    required this.points,
    required this.kind,
    required this.formatValue,
    this.semanticLabel,
    this.height = 150,
    this.pointLabel,
  });

  final List<TrendPoint> points;
  final TrendChartKind kind;

  /// Formats a value including its unit, for the readout.
  final String Function(double value) formatValue;
  final String? semanticLabel;
  final double height;

  /// Names a point in the readout. Defaults to its short start date. Use it
  /// when a point covers more than one day, such as a week.
  final String Function(TrendPoint point)? pointLabel;

  @override
  State<TrendChart> createState() => _TrendChartState();
}

class _TrendChartState extends State<TrendChart> {
  int? _selected;

  void _select(double dx, double width) {
    final count = widget.points.length;
    if (count == 0 || width <= 0) return;
    final i = (dx / width * count).floor().clamp(0, count - 1);
    if (i != _selected) setState(() => _selected = i);
  }

  @override
  void didUpdateWidget(covariant TrendChart old) {
    super.didUpdateWidget(old);
    if (old.points != widget.points) _selected = null;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final points = widget.points;
    final hasData = points.any((pt) => pt.value != null);

    if (!hasData) {
      return SizedBox(
        height: widget.height,
        child: Center(
          child: Text(
            'No data in this period',
            style: text.bodySmall,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final values = [for (final pt in points) pt.value];
    final labels = [for (final pt in points) formatShortDate(pt.start)];
    final selected = _selected;
    final selectedPoint = selected == null ? null : points[selected];

    final painter = switch (widget.kind) {
      TrendChartKind.line => LineChartPainter(
        values: values,
        labels: labels,
        lineColor: p.primary,
        gridColor: p.border,
        labelStyle: text.labelMedium!,
        selected: selected,
      ),
      TrendChartKind.bar => BarChartPainter(
        values: values,
        labels: labels,
        lineColor: p.primary,
        gridColor: p.border,
        labelStyle: text.labelMedium!,
        selected: selected,
      ),
    };

    final name = widget.pointLabel ?? (pt) => formatShortDate(pt.start);
    final readout = selectedPoint == null
        ? 'Tap the chart to see a value'
        : selectedPoint.value == null
        ? '${name(selectedPoint)}: no data'
        : '${name(selectedPoint)}: '
              '${widget.formatValue(selectedPoint.value!)}';

    return Semantics(
      label: widget.semanticLabel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(readout, style: text.labelMedium),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, constraints) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) =>
                  _select(d.localPosition.dx, constraints.maxWidth),
              onHorizontalDragUpdate: (d) =>
                  _select(d.localPosition.dx, constraints.maxWidth),
              child: SizedBox(
                height: widget.height,
                width: double.infinity,
                child: RepaintBoundary(child: CustomPaint(painter: painter)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
