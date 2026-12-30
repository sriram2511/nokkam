import 'package:material_ui/material_ui.dart';

import 'chart_scale.dart';

/// Shared layout for both painters: plot area above a strip of x labels.
class ChartFrame {
  ChartFrame(this.size, this.count)
    : plot = Rect.fromLTWH(0, 6, size.width, size.height - 6 - labelStrip);

  static const double labelStrip = 20;

  final Size size;
  final int count;
  final Rect plot;

  /// Horizontal centre of slot [i]. Slots are equal-width columns.
  double x(int i) => plot.left + plot.width * (i + 0.5) / count;
  double get slotWidth => plot.width / count;

  double y(ChartScale scale, double value) =>
      plot.bottom - plot.height * scale.fraction(value);
}

abstract class _BaseChartPainter extends CustomPainter {
  _BaseChartPainter({
    required this.values,
    required this.labels,
    required this.lineColor,
    required this.gridColor,
    required this.labelStyle,
    required this.selected,
  });

  final List<double?> values;

  /// One label per slot; only a few are drawn so they never overlap.
  final List<String> labels;
  final Color lineColor;
  final Color gridColor;
  final TextStyle labelStyle;
  final int? selected;

  bool get startAtZero;

  void paintData(Canvas canvas, ChartFrame frame, ChartScale scale);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final frame = ChartFrame(size, values.length);
    final scale = ChartScale.forValues(
      values.whereType<double>(),
      startAtZero: startAtZero,
    );

    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var i = 0; i <= 2; i++) {
      final y = frame.plot.bottom - frame.plot.height * i / 2;
      canvas.drawLine(Offset(frame.plot.left, y), Offset(size.width, y), grid);
    }

    paintData(canvas, frame, scale);
    _paintLabels(canvas, frame);
  }

  void _paintLabels(Canvas canvas, ChartFrame frame) {
    if (labels.isEmpty) return;
    // First, middle and last label: enough context, never crowded.
    final indexes = <int>{0, labels.length ~/ 2, labels.length - 1};
    for (final i in indexes) {
      final tp = TextPainter(
        text: TextSpan(text: labels[i], style: labelStyle),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      var dx = frame.x(i) - tp.width / 2;
      dx = dx.clamp(0.0, frame.size.width - tp.width);
      tp.paint(canvas, Offset(dx, frame.plot.bottom + 4));
    }
  }

  @override
  bool shouldRepaint(covariant _BaseChartPainter old) =>
      old.values != values ||
      old.labels != labels ||
      old.lineColor != lineColor ||
      old.gridColor != gridColor ||
      old.selected != selected;
}

class BarChartPainter extends _BaseChartPainter {
  BarChartPainter({
    required super.values,
    required super.labels,
    required super.lineColor,
    required super.gridColor,
    required super.labelStyle,
    required super.selected,
  });

  @override
  bool get startAtZero => true;

  @override
  void paintData(Canvas canvas, ChartFrame frame, ChartScale scale) {
    final barWidth = (frame.slotWidth * 0.6).clamp(3.0, 28.0);
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v == null || v <= 0) continue;
      final top = frame.y(scale, v);
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTRB(
          frame.x(i) - barWidth / 2,
          top,
          frame.x(i) + barWidth / 2,
          frame.plot.bottom,
        ),
        topLeft: const Radius.circular(3),
        topRight: const Radius.circular(3),
      );
      final dimmed = selected != null && selected != i;
      canvas.drawRRect(
        rect,
        Paint()..color = lineColor.withValues(alpha: dimmed ? 0.35 : 1),
      );
    }
  }
}

class LineChartPainter extends _BaseChartPainter {
  LineChartPainter({
    required super.values,
    required super.labels,
    required super.lineColor,
    required super.gridColor,
    required super.labelStyle,
    required super.selected,
  });

  @override
  bool get startAtZero => false;

  @override
  void paintData(Canvas canvas, ChartFrame frame, ChartScale scale) {
    final path = Path();
    var started = false;
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v == null) continue;
      final o = Offset(frame.x(i), frame.y(scale, v));
      if (started) {
        path.lineTo(o.dx, o.dy);
      } else {
        path.moveTo(o.dx, o.dy);
        started = true;
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );

    final dotCount = values.whereType<double>().length;
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v == null) continue;
      final isSelected = selected == i;
      // Dots on sparse data and on the selected point; a clean line otherwise.
      if (dotCount > 14 && !isSelected) continue;
      canvas.drawCircle(
        Offset(frame.x(i), frame.y(scale, v)),
        isSelected ? 5 : 3,
        Paint()..color = lineColor,
      );
    }
  }
}
