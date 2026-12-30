import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nokkam/core/theme/app_theme.dart';
import 'package:nokkam/data/providers.dart';
import 'package:nokkam/domain/models/habit.dart';
import 'package:nokkam/domain/models/insights.dart';
import 'package:nokkam/domain/models/insights_range.dart';
import 'package:nokkam/features/insights/insights_page.dart';
import 'package:nokkam/features/insights/providers/insights_providers.dart';
import 'package:nokkam/shared/charts/trend_chart.dart';

import '../helpers/fakes.dart';

// Made-up fixtures. "Today" is Wednesday 15 January 2025. The fake
// repository returns canned rows, so no database is involved.
final _now = DateTime(2025, 1, 15, 9);
DateTime _d(int day, [int month = 1, int year = 2025]) =>
    DateTime(year, month, day);

List<DayValue> _run(int from, int to, double value) => [
  for (var d = from; d <= to; d++) DayValue(_d(d), value),
];

/// Data for every section, current week 9 to 15 Jan and the week before.
InsightsRawData _full() => InsightsRawData(
  sleepMinutes: [..._run(10, 14, 450), ..._run(3, 7, 400)],
  steps: [..._run(10, 14, 10000), ..._run(3, 7, 8000)],
  weight: [DayValue(_d(10), 72), DayValue(_d(14), 71.2)],
  workouts: [WorkoutDay(day: _d(11), count: 2, minutes: 70)],
  meals: [
    for (var d = 9; d <= 14; d++) MealDay(day: _d(d), meals: 3, calories: 2000),
    for (var d = 3; d <= 7; d++) MealDay(day: _d(d), meals: 3, calories: 2400),
  ],
  calorieTargets: [CalorieTarget(effectiveFrom: _d(1), calories: 2000)],
  reading: [
    for (final d in [9, 10, 12, 13])
      ReadingDay(day: _d(d), pages: 25, sessions: 1),
    for (final d in [3, 4, 5]) ReadingDay(day: _d(d), pages: 10, sessions: 1),
  ],
  readingDailyGoal: 20,
  booksCompleted: [CompletedBook(title: 'Test Book', date: _d(12))],
  screenTimeMinutes: [..._run(10, 14, 120), ..._run(3, 7, 180)],
  screenTimeStart: _d(1),
  screenTimeDailyTargetMinutes: 150,
  habits: [Habit(id: 1, name: 'Stretch', startDate: _d(1, 12, 2024))],
  habitCompletions: {
    1: {
      for (final d in [9, 10, 11, 12, 13]) _d(d),
      for (final d in [3, 4]) _d(d),
    },
  },
);

class _Harness {
  _Harness([InsightsRawData? data])
    : repo = FakeInsightsRepository(data ?? const InsightsRawData.empty());

  final FakeInsightsRepository repo;

  List<Override> get _overrides => [
    clockProvider.overrideWithValue(() => _now),
    insightsRepositoryProvider.overrideWithValue(repo),
  ];

  Future<void> pump(
    WidgetTester tester, {
    ThemeMode mode = ThemeMode.light,
    Size size = const Size(900, 4000),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: _overrides,
        child: MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: mode,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const InsightsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(InsightsPage)));

void main() {
  group('states', () {
    testWidgets('empty database shows a clear empty state', (tester) async {
      await _Harness().pump(tester);
      expect(find.text('Nothing recorded'), findsOneWidget);
      expect(find.textContaining('no data in this period'), findsOneWidget);
      expect(find.byType(TrendChart), findsNothing);
      expect(find.textContaining('does not combine metrics'), findsOneWidget);
    });

    testWidgets('a load error is shown and Retry loads again', (tester) async {
      final h = _Harness(_full())..repo.error = StateError('boom');
      await h.pump(tester);
      expect(find.text("Couldn't load this data."), findsOneWidget);
      expect(find.text('Highlights'), findsNothing);

      h.repo.error = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Highlights'), findsOneWidget);
    });

    testWidgets('populated page shows each section', (tester) async {
      await _Harness(_full()).pump(tester);
      for (final title in [
        'Highlights',
        'Habits',
        'Reading',
        'Sleep',
        'Activity',
        'Nutrition',
        'Screen time',
        'Weight',
        'Milestones',
      ]) {
        expect(find.text(title), findsOneWidget, reason: title);
      }
    });

    testWidgets('too little data says so instead of showing a figure', (
      tester,
    ) async {
      await _Harness(
        InsightsRawData(
          sleepMinutes: [DayValue(_d(13), 400), DayValue(_d(14), 420)],
        ),
      ).pump(tester);
      expect(
        find.text('Not enough data yet: 2 of 3 days needed.'),
        findsOneWidget,
      );
      expect(find.text('No data in this period.'), findsWidgets);
      expect(find.textContaining('a night'), findsNothing);
    });
  });

  group('figures', () {
    testWidgets('sleep is shown without a verdict', (tester) async {
      await _Harness(_full()).pump(tester);
      expect(find.text('7h 30m a night'), findsOneWidget);
      expect(find.textContaining('Higher, +'), findsOneWidget);
      expect(find.textContaining('better or worse'), findsOneWidget);
    });

    testWidgets('steps and screen time carry a verdict', (tester) async {
      await _Harness(_full()).pump(tester);
      expect(find.text('10,000 steps a day'), findsOneWidget);
      expect(find.textContaining('Improved, +'), findsWidgets);
      expect(find.text('Daily steps improved'), findsOneWidget);
      expect(find.text('Screen time improved'), findsOneWidget);
    });

    testWidgets('comparison dates are displayed', (tester) async {
      await _Harness(_full()).pump(tester);
      expect(
        find.textContaining(
          'Showing 9 Jan \u2013 15 Jan and comparing with 2 Jan \u2013 8 Jan.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('weight shows its change with no verdict', (tester) async {
      await _Harness(_full()).pump(tester);
      expect(find.text('-0.8 kg'), findsOneWidget);
      expect(find.text('72 to 71.2 kg over this period'), findsOneWidget);
      expect(
        find.textContaining('without a good or bad label'),
        findsOneWidget,
      );
    });

    testWidgets('a single weight is not enough for a change', (tester) async {
      await _Harness(InsightsRawData(weight: [DayValue(_d(10), 72)]))
          .pump(tester);
      expect(
        find.textContaining('Only 1 weight logged. Two or more are needed'),
        findsOneWidget,
      );
    });

    testWidgets('workouts and nutrition detail lines', (tester) async {
      await _Harness(_full()).pump(tester);
      expect(find.text('2 workouts on 1 day, 1h 10m in total'), findsOneWidget);
      expect(find.text('Meal logging'), findsOneWidget);
      expect(find.text('Calorie target (within 10%)'), findsOneWidget);
    });

    testWidgets('milestones list real achievements', (tester) async {
      await _Harness(_full()).pump(tester);
      expect(find.text('1 book completed'), findsOneWidget);
      expect(find.text('Test Book'), findsOneWidget);
      expect(find.text('10,000 steps in a day'), findsOneWidget);
    });

    testWidgets('no milestones says so', (tester) async {
      await _Harness(InsightsRawData(sleepMinutes: _run(11, 14, 420)))
          .pump(tester);
      expect(find.text('No milestones in this period yet.'), findsOneWidget);
    });

    testWidgets('highlights explain when there is nothing to report', (
      tester,
    ) async {
      await _Harness(InsightsRawData(sleepMinutes: _run(11, 14, 420)))
          .pump(tester);
      expect(find.textContaining('Nothing to report yet'), findsOneWidget);
    });

    testWidgets('charts appear only when there is something to plot', (
      tester,
    ) async {
      await _Harness(InsightsRawData(sleepMinutes: [DayValue(_d(14), 420)]))
          .pump(tester);
      expect(find.byType(TrendChart), findsNothing);

      await _Harness(_full()).pump(tester);
      expect(find.byType(TrendChart), findsWidgets);
    });

    testWidgets('screen-time history start is noted', (tester) async {
      await _Harness(
        InsightsRawData(
          screenTimeStart: _d(11),
          screenTimeMinutes: _run(11, 14, 100),
        ),
      ).pump(tester);
      expect(
        find.text('Screen-time history starts on 11 Jan.'),
        findsOneWidget,
      );
    });
  });

  group('range selection', () {
    testWidgets('week is the default and reads 14 days', (tester) async {
      final h = _Harness(_full());
      await h.pump(tester);
      expect(h.repo.requested.single.from, _d(2));
      expect(h.repo.requested.single.to, _d(15));
    });

    testWidgets('Month compares with the previous calendar month', (
      tester,
    ) async {
      final h = _Harness(_full());
      await h.pump(tester);
      await tester.tap(find.text('Month'));
      await tester.pumpAndSettle();
      expect(h.repo.requested.last.from, _d(1, 12, 2024));
      expect(h.repo.requested.last.to, _d(15));
      expect(
        find.textContaining(
          'Showing 1 Jan \u2013 15 Jan and comparing with '
          '1 Dec 2024 \u2013 31 Dec 2024.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('3 months compares with the three months before', (
      tester,
    ) async {
      final h = _Harness(_full());
      await h.pump(tester);
      await tester.tap(find.text('3 months'));
      await tester.pumpAndSettle();
      expect(h.repo.requested.last.from, _d(1, 8, 2024));
      expect(
        find.textContaining(
          'Showing 1 Nov 2024 \u2013 15 Jan and comparing with '
          '1 Aug 2024 \u2013 31 Oct 2024.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a custom range is applied and compared with the period '
        'before it', (tester) async {
      final h = _Harness(_full());
      await h.pump(tester);
      _container(tester)
          .read(insightsSelectionProvider.notifier)
          .selectCustom(_d(1), _d(10));
      await tester.pumpAndSettle();
      expect(h.repo.requested.last.from, _d(22, 12, 2024));
      expect(h.repo.requested.last.to, _d(10));
      expect(
        find.textContaining(
          'Showing 1 Jan \u2013 10 Jan and comparing with '
          '22 Dec 2024 \u2013 31 Dec 2024.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a custom range over 12 months is refused', (tester) async {
      final h = _Harness(_full());
      await h.pump(tester);
      final notifier = _container(tester)
          .read(insightsSelectionProvider.notifier);
      expect(
        () => notifier.selectCustom(_d(1, 1, 2024), _d(15)),
        throwsArgumentError,
      );
      await tester.pumpAndSettle();
      expect(
        _container(tester).read(insightsSelectionProvider).preset,
        InsightsPreset.week,
      );
    });

    testWidgets('a long range uses weekly buckets in its charts', (
      tester,
    ) async {
      final h = _Harness(_full());
      await h.pump(tester);
      await tester.tap(find.text('3 months'));
      await tester.pumpAndSettle();
      final report = await _container(tester)
          .read(insightsReportProvider.future);
      expect(report.range.bucket.name, 'week');
      expect(report.sleep.series.length, greaterThan(7));
    });
  });

  group('layout', () {
    testWidgets('fits a 360 px phone at large text, light and dark', (
      tester,
    ) async {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        await _Harness(
          _full(),
        ).pump(tester, mode: mode, size: const Size(360, 8000), textScale: 1.6);
        expect(tester.takeException(), isNull, reason: mode.name);
        expect(find.text('Highlights'), findsOneWidget);
      }
    });

    testWidgets('the empty state fits a small screen', (tester) async {
      await _Harness().pump(tester, size: const Size(320, 640), textScale: 1.6);
      expect(tester.takeException(), isNull);
    });
  });

  group('metrics are not combined', () {
    testWidgets('no overall score is shown', (tester) async {
      await _Harness(_full()).pump(tester);
      expect(find.textContaining('score'), findsNothing);
      expect(find.textContaining('correlat'), findsNothing);
    });
  });
}
