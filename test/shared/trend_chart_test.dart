import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nokkam/core/theme/app_theme.dart';
import 'package:nokkam/domain/services/trend_calculator.dart';
import 'package:nokkam/shared/charts/chart_scale.dart';
import 'package:nokkam/shared/charts/labeled_bar_chart.dart';
import 'package:nokkam/shared/charts/trend_chart.dart';

final _points = [
  TrendPoint(start: DateTime(2025, 1, 6), value: 10),
  TrendPoint(start: DateTime(2025, 1, 13), value: null),
  TrendPoint(start: DateTime(2025, 1, 20), value: 30),
];

Future<void> _pump(WidgetTester tester, Widget chart) => tester.pumpWidget(
  MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(body: SizedBox(width: 300, child: chart)),
  ),
);

void main() {
  group('TrendChart', () {
    testWidgets('names a tapped point by its start date by default', (
      tester,
    ) async {
      await _pump(
        tester,
        TrendChart(
          points: _points,
          kind: TrendChartKind.bar,
          formatValue: (v) => '${v.round()} units',
        ),
      );
      expect(find.text('Tap the chart to see a value'), findsOneWidget);
      await tester.tapAt(
        tester.getTopLeft(find.byType(CustomPaint).last) + const Offset(10, 60),
      );
      await tester.pump();
      expect(find.text('6 Jan: 10 units'), findsOneWidget);
    });

    testWidgets('uses pointLabel when given, including for gaps', (
      tester,
    ) async {
      await _pump(
        tester,
        TrendChart(
          points: _points,
          kind: TrendChartKind.line,
          formatValue: (v) => '${v.round()} units',
          pointLabel: (p) => 'Week of ${p.start.day}',
        ),
      );
      final box = tester.getTopLeft(find.byType(CustomPaint).last);
      await tester.tapAt(box + const Offset(150, 60));
      await tester.pump();
      expect(find.text('Week of 13: no data'), findsOneWidget);
      await tester.tapAt(box + const Offset(290, 60));
      await tester.pump();
      expect(find.text('Week of 20: 30 units'), findsOneWidget);
    });

    testWidgets('says so when no point has a value', (tester) async {
      await _pump(
        tester,
        TrendChart(
          points: [TrendPoint(start: DateTime(2025, 1, 6), value: null)],
          kind: TrendChartKind.bar,
          formatValue: (v) => '$v',
        ),
      );
      expect(find.text('No data in this period'), findsOneWidget);
    });
  });

  group('ChartScale', () {
    test('bars start at zero, lines zoom in', () {
      final bar = ChartScale.forValues([10, 20], startAtZero: true);
      expect(bar.min, 0);
      expect(bar.max, 20);
      final line = ChartScale.forValues([10, 20], startAtZero: false);
      expect(line.min, lessThan(10));
      expect(line.max, greaterThan(20));
    });
  });

  group('BarChart', () {
    testWidgets('a bar without data is not drawn as a value', (tester) async {
      await _pump(
        tester,
        const BarChart(
          bars: [
            ChartBar(label: 'M', value: Duration(minutes: 30), caption: '30m'),
            ChartBar(label: 'T', value: null),
          ],
        ),
      );
      expect(find.bySemanticsLabel('M, 30m'), findsOneWidget);
      expect(find.bySemanticsLabel('T, no data'), findsOneWidget);
    });
  });
}
