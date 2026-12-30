import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nokkam/app.dart';
import 'package:nokkam/core/theme/app_theme.dart';
import 'package:nokkam/data/providers.dart';
import 'package:nokkam/domain/models/health_metric.dart';
import 'package:nokkam/domain/models/workout.dart';
import 'package:nokkam/features/health/health_page.dart';
import 'package:nokkam/features/health/health_section.dart';

import '../helpers/fakes.dart';

/// Wednesday 15 January 2025, 09:00 local time.
final _now = DateTime(2025, 1, 15, 9);

int _nextId = 1;

HealthMetric _metric(
  HealthMetricType type,
  double value,
  DateTime at, {
  String unit = 'kg',
  MetricSource source = MetricSource.manual,
}) => HealthMetric(
  id: _nextId++,
  type: type,
  value: value,
  unit: unit,
  measuredAt: at,
  source: source,
);

class _Harness {
  _Harness({
    List<HealthMetric> metrics = const [],
    List<Workout> workouts = const [],
  }) : health = FakeHealthRepository(metrics: metrics),
       workouts = FakeWorkoutRepository(workouts: workouts);

  final FakeHealthRepository health;
  final FakeWorkoutRepository workouts;
  final settings = FakeSettingsRepository();

  List<Override> get _overrides => [
    clockProvider.overrideWithValue(() => _now),
    healthRepositoryProvider.overrideWithValue(health),
    keyValueStoreProvider.overrideWithValue(FakeKeyValueStore()),
    workoutRepositoryProvider.overrideWithValue(workouts),
    settingsRepositoryProvider.overrideWithValue(settings),
    habitRepositoryProvider.overrideWithValue(FakeHabitRepository()),
    priorityRepositoryProvider.overrideWithValue(FakePriorityRepository()),
    nutritionRepositoryProvider.overrideWithValue(FakeNutritionRepository()),
    screenTimeRepositoryProvider.overrideWithValue(FakeScreenTimeRepository()),
  ];

  void _size(WidgetTester tester) {
    tester.view.physicalSize = const Size(900, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  /// The Health page on its own.
  Future<void> pumpHealth(
    WidgetTester tester, {
    HealthSection section = HealthSection.overview,
    ThemeMode mode = ThemeMode.light,
  }) async {
    _size(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: _overrides,
        child: MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: mode,
          home: HealthPage(initialSection: section),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The whole app, starting on the dashboard.
  Future<void> pumpApp(WidgetTester tester) async {
    _size(tester);
    await tester.pumpWidget(
      ProviderScope(overrides: _overrides, child: const NokkamApp()),
    );
    await tester.pumpAndSettle();
  }
}

Future<void> _openLogMenu(WidgetTester tester, String item) async {
  await tester.tap(find.byTooltip('Log health data'));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(ListTile, item));
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.widgetWithText(TextFormField, label);

void main() {
  group('overview', () {
    testWidgets('empty state explains what to do and mentions Health Connect', (
      tester,
    ) async {
      await _Harness().pumpHealth(tester);

      expect(find.text('Nothing tracked yet'), findsOneWidget);
      expect(find.text('Log weight'), findsOneWidget);
      expect(find.text('Log workout'), findsOneWidget);
      expect(
        find.textContaining('Health Connect works on Android only'),
        findsOneWidget,
      );
      expect(find.textContaining('does not diagnose'), findsOneWidget);
      // Nothing is invented.
      expect(find.textContaining('Imported'), findsNothing);
    });

    testWidgets('shows latest figures, weekly progress and trends', (
      tester,
    ) async {
      final h = _Harness(
        metrics: [
          _metric(HealthMetricType.weight, 72.4, DateTime(2025, 1, 14, 8)),
          _metric(
            HealthMetricType.sleepMinutes,
            450,
            DateTime(2025, 1, 15, 12),
            unit: 'min',
          ),
          _metric(
            HealthMetricType.steps,
            8000,
            DateTime(2025, 1, 15, 12),
            unit: 'steps',
          ),
        ],
        workouts: [
          Workout(
            id: 1,
            type: WorkoutType.run,
            durationMinutes: 30,
            startedAt: DateTime(2025, 1, 14, 18),
            source: MetricSource.manual,
          ),
        ],
      );
      await h.pumpHealth(tester);

      expect(find.text('72.4 kg'), findsWidgets);
      expect(find.text('7h 30m'), findsWidgets);
      expect(find.text('Weekly progress'), findsOneWidget);
      expect(find.text('8,000'), findsWidgets);
      expect(find.text('1 (30m)'), findsOneWidget);
      expect(find.text('Trends'), findsOneWidget);
      expect(find.text('Needs height and weight'), findsOneWidget);
    });
  });

  group('activity', () {
    testWidgets('saving steps twice on one day edits the same entry', (
      tester,
    ) async {
      final h = _Harness();
      await h.pumpHealth(tester, section: HealthSection.activity);
      expect(find.text('Not logged today'), findsNWidgets(4));

      await _openLogMenu(tester, 'Steps');
      expect(find.text('Log steps'), findsWidgets);
      await tester.enterText(_field('Steps'), '8,000');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(find.textContaining('digits only'), findsOneWidget);

      await tester.enterText(_field('Steps'), '4000');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(h.health.metrics, hasLength(1));
      expect(h.health.metrics.single.value, 4000);

      await _openLogMenu(tester, 'Steps');
      // The existing entry for the day is loaded for editing.
      expect(find.text('Edit steps'), findsOneWidget);
      expect(find.text('4000'), findsOneWidget);
      await tester.enterText(_field('Steps'), '8200');
      await tester.tap(find.widgetWithText(FilledButton, 'Save changes'));
      await tester.pumpAndSettle();

      expect(h.health.metrics, hasLength(1));
      expect(h.health.metrics.single.value, 8200);
      expect(find.text('8,200'), findsWidgets);
    });

    testWidgets('imported value is primary and the manual one stays visible', (
      tester,
    ) async {
      final h = _Harness(
        metrics: [
          _metric(
            HealthMetricType.steps,
            8000,
            DateTime(2025, 1, 15, 12),
            unit: 'steps',
          ),
          _metric(
            HealthMetricType.steps,
            9500,
            DateTime(2025, 1, 15, 7),
            unit: 'steps',
            source: MetricSource.healthConnect,
          ),
        ],
      );
      await h.pumpHealth(tester, section: HealthSection.activity);

      expect(find.text('9,500'), findsWidgets);
      expect(find.text('Imported'), findsWidgets);
      expect(find.textContaining('Manual: 8,000'), findsWidgets);
      // The two values are not added together.
      expect(find.text('17,500'), findsNothing);
      // Imported data cannot be edited or deleted here; the manual one can.
      expect(find.byTooltip('Delete entry'), findsOneWidget);
      expect(h.health.metrics, hasLength(2));
    });

    testWidgets('calories burned are shown only when logged', (tester) async {
      final h = _Harness();
      await h.pumpHealth(tester, section: HealthSection.activity);
      expect(find.text('Calories burned'), findsWidgets);
      expect(find.textContaining('kcal'), findsNothing);

      await _openLogMenu(tester, 'Calories burned');
      await tester.enterText(_field('Calories burned (kcal)'), '450');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(h.health.metrics.single.type, HealthMetricType.caloriesBurned);
      expect(find.text('450 kcal'), findsWidgets);
    });
  });

  group('sleep', () {
    testWidgets('logs hours and minutes and says quality is not shown', (
      tester,
    ) async {
      final h = _Harness();
      await h.pumpHealth(tester, section: HealthSection.sleep);
      expect(find.textContaining('Sleep quality is not shown'), findsOneWidget);
      expect(find.textContaining('works on Android only'), findsOneWidget);

      await _openLogMenu(tester, 'Sleep');
      await tester.enterText(_field('Hours'), '7');
      await tester.enterText(_field('Minutes'), '75');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(find.text('Minutes must be between 0 and 59'), findsOneWidget);

      await tester.enterText(_field('Minutes'), '30');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(h.health.metrics.single.value, 450);
      expect(find.text('7h 30m'), findsWidgets);
    });
  });

  group('body', () {
    testWidgets('keeps every weight entry in its original unit', (
      tester,
    ) async {
      final h = _Harness(
        metrics: [
          _metric(HealthMetricType.weight, 72.0, DateTime(2025, 1, 14, 7)),
          _metric(HealthMetricType.weight, 72.6, DateTime(2025, 1, 14, 21)),
          _metric(
            HealthMetricType.weight,
            160,
            DateTime(2025, 1, 10, 8),
            unit: 'lb',
          ),
        ],
      );
      await h.pumpHealth(tester, section: HealthSection.body);

      expect(find.text('72 kg'), findsOneWidget);
      expect(find.text('72.6 kg'), findsWidgets);
      expect(find.text('160 lb'), findsOneWidget);
      expect(h.health.metrics.map((m) => m.unit), contains('lb'));
    });

    testWidgets('BMI needs a height, then uses the latest weight', (
      tester,
    ) async {
      final h = _Harness(
        metrics: [
          _metric(HealthMetricType.weight, 72, DateTime(2025, 1, 14, 8)),
        ],
      );
      await h.pumpHealth(tester, section: HealthSection.body);

      expect(find.text('Add your height to see your BMI.'), findsOneWidget);
      await tester.tap(find.text('Set height'));
      await tester.pumpAndSettle();

      await tester.enterText(_field('Height (cm)'), '50');
      await tester.tap(find.text('Save height'));
      await tester.pumpAndSettle();
      expect(find.textContaining('between 100 and 250'), findsOneWidget);

      await tester.enterText(_field('Height (cm)'), '175');
      await tester.tap(find.text('Save height'));
      await tester.pumpAndSettle();

      expect(find.text('23.5'), findsOneWidget);
      expect(find.textContaining('not a diagnosis'), findsOneWidget);
      expect(h.settings.currentHeight, 175);
    });

    testWidgets('body fat can be logged several times a day', (tester) async {
      final h = _Harness();
      await h.pumpHealth(tester, section: HealthSection.body);
      await tester.tap(find.text('Body fat'));
      await tester.pumpAndSettle();

      for (final value in ['18.5', '18.2']) {
        await _openLogMenu(tester, 'Body fat');
        await tester.enterText(_field('Body fat (%)'), value);
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();
      }
      expect(
        h.health.metrics.where((m) => m.type == HealthMetricType.bodyFat),
        hasLength(2),
      );
      expect(find.text('18.5 %'), findsOneWidget);
      expect(find.text('18.2 %'), findsWidgets);
    });
  });

  group('workouts', () {
    testWidgets('empty, add with a custom type, edit and delete', (
      tester,
    ) async {
      final h = _Harness();
      await h.pumpHealth(tester, section: HealthSection.workouts);
      expect(find.text('No workouts logged yet.'), findsOneWidget);

      await tester.tap(find.text('Log workout'));
      await tester.pumpAndSettle();
      for (final label in const [
        'Walk',
        'Run',
        'Cycle',
        'Strength',
        'Yoga',
        'Swim',
        'Sports',
        'Other',
      ]) {
        expect(find.widgetWithText(ChoiceChip, label), findsOneWidget);
      }

      await tester.tap(find.widgetWithText(FilledButton, 'Save workout'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a duration'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Other'));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Workout name (optional)'), 'Climbing');
      await tester.enterText(_field('Duration (minutes)'), '60');
      await tester.enterText(_field('Notes (optional)'), 'Indoor wall');
      await tester.tap(find.widgetWithText(FilledButton, 'Save workout'));
      await tester.pumpAndSettle();

      expect(h.workouts.items, hasLength(1));
      expect(h.workouts.items.single.displayName, 'Climbing');
      expect(find.text('Climbing, 1h 00m'), findsOneWidget);
      expect(find.text('Indoor wall'), findsOneWidget);
      expect(find.text('Manual'), findsOneWidget);

      await tester.tap(find.text('Climbing, 1h 00m'));
      await tester.pumpAndSettle();
      expect(find.text('Edit workout'), findsOneWidget);
      await tester.enterText(_field('Duration (minutes)'), '45');
      await tester.tap(find.widgetWithText(FilledButton, 'Save changes'));
      await tester.pumpAndSettle();
      expect(h.workouts.items.single.durationMinutes, 45);

      await tester.tap(find.byTooltip('Delete workout'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(h.workouts.items, isEmpty);
      expect(find.text('No workouts logged yet.'), findsOneWidget);
    });
  });

  group('integration with the dashboard', () {
    testWidgets('a dashboard tile opens the matching Health section', (
      tester,
    ) async {
      final h = _Harness();
      await h.pumpApp(tester);

      await tester.tap(find.text('Steps'));
      await tester.pumpAndSettle();

      // Landed on the Activity tab of the Health page.
      expect(find.text('Not logged today'), findsWidgets);
      expect(find.text('Active minutes'), findsWidgets);
    });

    testWidgets('quick actions can log a workout', (tester) async {
      final h = _Harness();
      await h.pumpApp(tester);

      await tester.tap(find.byTooltip('Quick actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log workout'));
      await tester.pumpAndSettle();

      await tester.enterText(_field('Duration (minutes)'), '30');
      await tester.tap(find.widgetWithText(FilledButton, 'Save workout'));
      await tester.pumpAndSettle();

      expect(h.workouts.items.single.type, WorkoutType.walk);
      expect(h.workouts.items.single.durationMinutes, 30);
    });
  });

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('every tab renders without errors in $mode', (tester) async {
      final h = _Harness(
        metrics: [
          for (var d = 0; d < 20; d++) ...[
            _metric(
              HealthMetricType.weight,
              72 - d * 0.1,
              DateTime(2025, 1, 15 - d, 8),
            ),
            _metric(
              HealthMetricType.steps,
              6000.0 + d * 100,
              DateTime(2025, 1, 15 - d, 12),
              unit: 'steps',
            ),
            _metric(
              HealthMetricType.sleepMinutes,
              420.0 + d,
              DateTime(2025, 1, 15 - d, 12),
              unit: 'min',
            ),
          ],
        ],
        workouts: [
          Workout(
            id: 1,
            type: WorkoutType.yoga,
            durationMinutes: 40,
            startedAt: DateTime(2025, 1, 13, 7),
            source: MetricSource.manual,
          ),
        ],
      );
      await h.pumpHealth(tester, mode: mode);
      for (final section in HealthSection.values) {
        await tester.tap(find.widgetWithText(Tab, section.label));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });
  }
}
