import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nokkam/app.dart';
import 'package:nokkam/core/theme/app_palette.dart';
import 'package:nokkam/data/providers.dart';
import 'package:nokkam/domain/models/ai.dart';
import 'package:nokkam/domain/models/habit.dart';
import 'package:nokkam/domain/models/health_metric.dart';
import 'package:nokkam/domain/models/nutrition.dart';
import 'package:nokkam/domain/models/priority.dart';
import 'package:nokkam/domain/models/screen_time.dart';
import 'package:nokkam/domain/repositories/repositories.dart';

import '../helpers/fakes.dart';

/// Wednesday 15 January 2025, 09:00 local time.
final _now = DateTime(2025, 1, 15, 9);

/// AI is off and there are no conversations. Only lets the AI Assistant page
/// open from the drawer without a database.
class _AiOffSettings implements AiSettingsRepository {
  @override
  Stream<AiSettings> watch() => Stream.value(const AiSettings());
  @override
  Future<AiSettings> read() async => const AiSettings();
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _NoConversations implements AiConversationRepository {
  @override
  Stream<List<AiConversation>> watchConversations() => Stream.value(const []);
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Harness {
  _Harness({
    List<Habit> habits = const [],
    List<Priority> priorities = const [],
    List<HealthMetric> metrics = const [],
    NutritionDailySummary nutrition = const NutritionDailySummary.empty(),
    ScreenTimeState screenTime = const ScreenTimePermissionMissing(),
  }) : habitRepo = FakeHabitRepository(habits: habits),
       priorityRepo = FakePriorityRepository(priorities: priorities),
       healthRepo = FakeHealthRepository(metrics: metrics),
       nutritionRepo = FakeNutritionRepository(nutrition),
       screenTimeRepo = FakeScreenTimeRepository(screenTime);

  final FakeHabitRepository habitRepo;
  final FakePriorityRepository priorityRepo;
  final FakeHealthRepository healthRepo;
  final FakeNutritionRepository nutritionRepo;
  final FakeScreenTimeRepository screenTimeRepo;

  Future<void> pump(WidgetTester tester) async {
    // A tall surface so every lazily built section is in the viewport.
    tester.view.physicalSize = const Size(900, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          clockProvider.overrideWithValue(() => _now),
          habitRepositoryProvider.overrideWithValue(habitRepo),
          priorityRepositoryProvider.overrideWithValue(priorityRepo),
          healthRepositoryProvider.overrideWithValue(healthRepo),
          nutritionRepositoryProvider.overrideWithValue(nutritionRepo),
          screenTimeRepositoryProvider.overrideWithValue(screenTimeRepo),
          settingsRepositoryProvider.overrideWithValue(
            FakeSettingsRepository(),
          ),
          aiSettingsRepositoryProvider.overrideWithValue(_AiOffSettings()),
          aiConversationRepositoryProvider.overrideWithValue(
            _NoConversations(),
          ),
        ],
        child: const NokkamApp(),
      ),
    );
    await tester.pumpAndSettle();
  }
}

Priority _priority(int id, String title, {bool done = false}) => Priority(
  id: id,
  title: title,
  category: PriorityCategory.work,
  isCompleted: done,
  date: DateTime(2025, 1, 15),
);

void main() {
  testWidgets('shows greeting, local date and honest empty states', (
    tester,
  ) async {
    await _Harness().pump(tester);

    expect(find.text('Good morning.'), findsOneWidget);
    expect(find.text('WEDNESDAY, 15 JANUARY'), findsOneWidget);
    expect(find.text('NOKKAM'), findsOneWidget);

    expect(
      find.text('No activities yet. Add a habit or priority to begin.'),
      findsOneWidget,
    );
    expect(find.text('No priorities today.'), findsOneWidget);
    expect(find.text('No habits yet. Add your first habit.'), findsOneWidget);
    expect(find.text("Health data isn't available yet."), findsOneWidget);
    expect(find.text('--'), findsNWidgets(3));
    expect(find.text('No meals logged today.'), findsOneWidget);
    expect(find.text('Screen time access is not enabled.'), findsOneWidget);
    // No invented percentage.
    expect(find.textContaining('%'), findsNothing);
  });

  testWidgets('daily progress follows habit and priority completion', (
    tester,
  ) async {
    final h = _Harness(
      habits: const [
        Habit(id: 1, name: 'Read'),
        Habit(id: 2, name: 'Stretch'),
      ],
      priorities: [_priority(1, 'Ship release'), _priority(2, 'Pay rent')],
    );
    await h.pump(tester);

    expect(find.text('0%'), findsOneWidget);
    expect(find.text('0 of 4 activities completed.'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('priority-1')),
        matching: find.byType(Checkbox),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('25%'), findsOneWidget);
    expect(find.text('1 of 4 activities completed.'), findsOneWidget);
    expect(h.priorityRepo.items.first.isCompleted, isTrue);

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('habit-1')),
        matching: find.byType(Checkbox),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('1/2'), findsNWidgets(2)); // priorities and habits counts

    // Undo the priority.
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('priority-1')),
        matching: find.byType(Checkbox),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('25%'), findsOneWidget);
    expect(h.priorityRepo.items.first.isCompleted, isFalse);
  });

  testWidgets('breakdown sheet lists habits and priorities', (tester) async {
    await _Harness(
      habits: const [Habit(id: 1, name: 'Read')],
      priorities: [_priority(1, 'Ship', done: true)],
    ).pump(tester);

    await tester.tap(find.text('Breakdown'));
    await tester.pumpAndSettle();

    expect(find.text('Progress breakdown'), findsOneWidget);
    expect(find.text('0 of 1'), findsOneWidget); // habits
    expect(find.text('1 of 1'), findsOneWidget); // priorities
    expect(find.text('1 of 2'), findsOneWidget); // total
  });

  testWidgets('adds a priority through the quick-action sheet', (tester) async {
    final h = _Harness();
    await h.pump(tester);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    for (final label in const [
      'Log meal',
      'Log weight',
      'Update reading progress',
      'Add habit',
      'Add priority',
      'Quick note',
    ]) {
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text(label),
        ),
        findsOneWidget,
        reason: label,
      );
    }

    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Add priority'),
      ),
    );
    await tester.pumpAndSettle();

    // Validation blocks an empty title.
    await tester.tap(find.widgetWithText(FilledButton, 'Add priority'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a title'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, 'Call the bank');
    await tester.tap(find.widgetWithText(FilledButton, 'Add priority'));
    await tester.pumpAndSettle();

    expect(find.text('Call the bank'), findsOneWidget);
    expect(h.priorityRepo.items.single.title, 'Call the bank');
    expect(find.text('0%'), findsOneWidget);
  });

  testWidgets('edits and deletes a priority', (tester) async {
    final h = _Harness(priorities: [_priority(1, 'Draft plan')]);
    await h.pump(tester);

    await tester.tap(find.text('Draft plan'));
    await tester.pumpAndSettle();
    expect(find.text('Edit priority'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, 'Final plan');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.text('Final plan'), findsOneWidget);

    await tester.tap(find.text('Final plan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete priority'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(h.priorityRepo.items, isEmpty);
    expect(find.text('No priorities today.'), findsOneWidget);
  });

  testWidgets('adds a habit', (tester) async {
    final h = _Harness();
    await h.pump(tester);

    await tester.tap(find.text('Add habit').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Meditate');
    await tester.tap(find.widgetWithText(FilledButton, 'Add habit'));
    await tester.pumpAndSettle();

    expect(find.text('Meditate'), findsOneWidget);
    expect(find.text('0/1'), findsOneWidget);
  });

  testWidgets('weight sheet validates, saves and shows latest weight', (
    tester,
  ) async {
    final h = _Harness();
    await h.pump(tester);

    await tester.tap(find.text('Log weight').first);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), '5');
    await tester.tap(find.widgetWithText(FilledButton, 'Save weight'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Enter a value between'), findsOneWidget);
    expect(h.healthRepo.metrics, isEmpty);

    await tester.enterText(find.byType(TextFormField), '72.4');
    await tester.tap(find.widgetWithText(FilledButton, 'Save weight'));
    await tester.pumpAndSettle();

    expect(h.healthRepo.metrics.single.value, 72.4);
    expect(h.healthRepo.metrics.single.unit, 'kg');
    expect(find.text('72.4 kg'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
  });

  testWidgets('a saved weight can be corrected from the sheet', (tester) async {
    final h = _Harness(
      metrics: [
        HealthMetric(
          id: 1,
          type: HealthMetricType.weight,
          value: 724, // typo
          unit: 'kg',
          measuredAt: DateTime(2025, 1, 14, 8),
          source: MetricSource.manual,
        ),
      ],
    );
    await h.pump(tester);
    expect(find.text('Yesterday'), findsOneWidget);

    await tester.tap(find.text('Log weight').first);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('724 kg'),
      ),
    ); // recent entry row
    await tester.pumpAndSettle();
    expect(find.text('Edit weight'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), '72.4');
    await tester.tap(find.widgetWithText(FilledButton, 'Save changes'));
    await tester.pumpAndSettle();

    expect(h.healthRepo.metrics.single.value, 72.4);
    expect(h.healthRepo.metrics.single.id, 1); // updated in place
    expect(
      h.healthRepo.metrics.single.measuredAt,
      DateTime(2025, 1, 14, 8),
      reason: 'original time kept when the day is unchanged',
    );
  });

  testWidgets('shows real health, nutrition and screen-time data', (
    tester,
  ) async {
    await _Harness(
      metrics: [
        HealthMetric(
          id: 1,
          type: HealthMetricType.steps,
          value: 8432,
          unit: 'steps',
          measuredAt: DateTime(2025, 1, 15, 8),
          source: MetricSource.manual,
        ),
        HealthMetric(
          id: 2,
          type: HealthMetricType.sleepMinutes,
          value: 440,
          unit: 'min',
          measuredAt: DateTime(2025, 1, 15, 7),
          source: MetricSource.manual,
        ),
      ],
      nutrition: const NutritionDailySummary(
        mealCount: 2,
        calories: 1450,
        proteinG: 82,
        carbsG: 160,
        fatG: 48,
        fibreG: 21,
        targetCalories: 2000,
      ),
      screenTime: const ScreenTimeAvailable(
        ScreenTimeDailySummary(
          total: Duration(hours: 3, minutes: 12),
          topAppLabel: 'Chrome',
          topAppDuration: Duration(hours: 1, minutes: 4),
        ),
      ),
    ).pump(tester);

    expect(find.text('8,432'), findsOneWidget);
    expect(find.text('7h 20m'), findsOneWidget);
    expect(find.text('--'), findsOneWidget); // weight not recorded
    expect(find.text("Health data isn't available yet."), findsNothing);

    expect(find.text('1,450'), findsOneWidget);
    expect(find.text('/ 2,000 kcal'), findsOneWidget);
    expect(find.text('550 kcal remaining'), findsOneWidget);
    expect(find.text('82 g'), findsOneWidget);

    expect(find.text('3h 12m'), findsOneWidget);
    expect(find.text('Chrome · 1h 04m'), findsOneWidget);
  });

  testWidgets('nutrition without a calorie target says so', (tester) async {
    await _Harness(
      nutrition: const NutritionDailySummary(
        mealCount: 1,
        calories: 600,
        proteinG: 30,
        carbsG: 70,
        fatG: 20,
        fibreG: 8,
      ),
    ).pump(tester);

    expect(find.text('No calorie target set.'), findsOneWidget);
    expect(find.textContaining('remaining'), findsNothing);
  });

  testWidgets('screen time permission prompt opens system settings', (
    tester,
  ) async {
    final h = _Harness();
    await h.pump(tester);

    expect(find.textContaining('needs Usage access'), findsOneWidget);
    await tester.tap(find.text('Open usage access settings'));
    await tester.pump();
    expect(h.screenTimeRepo.settingsOpened, 1);
  });

  testWidgets('drawer lists sections, navigates and highlights the page', (
    tester,
  ) async {
    await _Harness().pump(tester);

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    expect(find.text('Purpose. Progress. Perspective.'), findsOneWidget);
    for (final label in const [
      'MAIN',
      'YOUR LIFE',
      'YOUR PROGRESS',
      'Dashboard',
      'Health',
      'Nutrition',
      'Learning',
      'Discipline',
      'Digital Wellbeing',
      'Insights',
      'AI Assistant',
      'Settings',
    ]) {
      expect(find.text(label), findsWidgets, reason: label);
    }

    await tester.tap(find.text('AI Assistant'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'AI Assistant'), findsOneWidget);
    expect(find.text('AI Assistant is off'), findsOneWidget);

    // Back returns to the dashboard.
    final NavigatorState nav = tester.state(find.byType(Navigator));
    nav.pop();
    await tester.pumpAndSettle();
    expect(find.text('Good morning.'), findsOneWidget);
  });

  testWidgets('profile opens settings and theme can be switched', (
    tester,
  ) async {
    await _Harness().pump(tester);

    await tester.tap(find.byTooltip('Profile and settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    expect(find.text('APPEARANCE'), findsOneWidget);

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();

    final context = tester.element(find.text('APPEARANCE'));
    expect(
      Theme.of(context).extension<NokkamPalette>()!.background,
      NokkamPalette.dark.background,
    );
  });

  for (final brightness in Brightness.values) {
    testWidgets('renders without layout errors in $brightness', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      await _Harness(
        habits: const [Habit(id: 1, name: 'Read')],
        priorities: [_priority(1, 'Ship', done: true)],
      ).pump(tester);

      final context = tester.element(find.text('Good morning.'));
      final expected = brightness == Brightness.dark
          ? NokkamPalette.dark
          : NokkamPalette.light;
      expect(
        Theme.of(context).extension<NokkamPalette>()!.background,
        expected.background,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
