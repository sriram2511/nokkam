import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nokkam/app.dart';
import 'package:nokkam/core/theme/app_theme.dart';
import 'package:nokkam/data/providers.dart';
import 'package:nokkam/domain/models/habit.dart';
import 'package:nokkam/domain/models/nutrition.dart';
import 'package:nokkam/domain/models/personal_goal.dart';
import 'package:nokkam/domain/models/priority.dart';
import 'package:nokkam/domain/models/routine.dart';
import 'package:nokkam/features/discipline/discipline_page.dart';
import 'package:nokkam/features/discipline/habit_detail_page.dart';

import '../helpers/fakes.dart';

// All names and numbers are made-up fixtures. No test touches a database or
// the network. Repositories are replaced by in-memory fakes.

/// Wednesday 15 January 2025, 09:00 local time. This week starts Monday 13th.
final _now = DateTime(2025, 1, 15, 9);
DateTime _day(int d) => DateTime(2025, 1, d);

Habit _habit(
  int id,
  String name, {
  int mask = allWeekdays,
  DateTime? start,
  bool active = true,
  bool archived = false,
  HabitCategory category = HabitCategory.other,
}) => Habit(
  id: id,
  name: name,
  weekdayMask: mask,
  startDate: start ?? _day(1),
  isActive: active,
  isArchived: archived,
  category: category,
);

Priority _priority(
  int id,
  String title,
  DateTime date, {
  bool done = false,
  PriorityLevel level = PriorityLevel.medium,
  DateTime? due,
}) => Priority(
  id: id,
  title: title,
  category: PriorityCategory.work,
  isCompleted: done,
  date: date,
  level: level,
  dueDate: due,
);

class _Harness {
  _Harness({
    List<Habit> habits = const [],
    List<Priority> priorities = const [],
    List<PersonalGoal> goals = const [],
  }) : habits = FakeHabitRepository(habits: habits),
       priorities = FakePriorityRepository(priorities: priorities),
       goals = FakePersonalGoalRepository(goals: goals);

  final FakeHabitRepository habits;
  final FakePriorityRepository priorities;
  final routines = FakeRoutineRepository();
  final FakePersonalGoalRepository goals;

  List<Override> get _overrides => [
    clockProvider.overrideWithValue(() => _now),
    habitRepositoryProvider.overrideWithValue(habits),
    priorityRepositoryProvider.overrideWithValue(priorities),
    routineRepositoryProvider.overrideWithValue(routines),
    personalGoalRepositoryProvider.overrideWithValue(goals),
    healthRepositoryProvider.overrideWithValue(FakeHealthRepository()),
    workoutRepositoryProvider.overrideWithValue(FakeWorkoutRepository()),
    nutritionRepositoryProvider.overrideWithValue(
      FakeNutritionRepository(const NutritionDailySummary.empty()),
    ),
    screenTimeRepositoryProvider.overrideWithValue(FakeScreenTimeRepository()),
    settingsRepositoryProvider.overrideWithValue(FakeSettingsRepository()),
  ];

  void _size(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> pump(
    WidgetTester tester, {
    DisciplineSection section = DisciplineSection.today,
    ThemeMode mode = ThemeMode.light,
    Size size = const Size(900, 2400),
    Widget? page,
  }) async {
    _size(tester, size);
    await tester.pumpWidget(
      ProviderScope(
        overrides: _overrides,
        child: MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: mode,
          home: page ?? DisciplinePage(initialSection: section),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpApp(WidgetTester tester) async {
    _size(tester, const Size(900, 3200));
    await tester.pumpWidget(
      ProviderScope(overrides: _overrides, child: const NokkamApp()),
    );
    await tester.pumpAndSettle();
  }
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _tapText(WidgetTester tester, String text) =>
    _tap(tester, find.text(text).first);

Future<void> _openTab(WidgetTester tester, String label) =>
    _tap(tester, find.widgetWithText(Tab, label));

Future<void> _back(WidgetTester tester) async {
  final NavigatorState nav = tester.state(find.byType(Navigator).first);
  nav.pop();
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.widgetWithText(TextFormField, label);

Finder _checkbox(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(Checkbox),
);

Future<void> _toggle(WidgetTester tester, String key) =>
    _tap(tester, _checkbox(key));

bool _checked(WidgetTester tester, String key) =>
    tester.widget<Checkbox>(_checkbox(key)).value ?? false;

void main() {
  group('Today', () {
    testWidgets('shows honest empty states with nothing configured', (
      tester,
    ) async {
      await _Harness().pump(tester);

      expect(find.text('WEDNESDAY, 15 JANUARY'), findsNothing);
      expect(find.text('Wednesday, 15 January'), findsOneWidget);
      expect(find.text('Nothing planned today.'), findsOneWidget);
      expect(find.text('No habits yet. Add your first habit.'), findsOneWidget);
      expect(
        find.text('No routines yet. Add a morning or evening routine.'),
        findsOneWidget,
      );
      expect(find.text('No priorities today.'), findsOneWidget);
      expect(find.textContaining('%'), findsNothing);
    });

    testWidgets('lists only habits scheduled today', (tester) async {
      final h = _Harness(
        habits: [
          _habit(1, 'Daily read'),
          _habit(2, 'Monday run', mask: maskFromWeekdays([1])),
          _habit(3, 'Wednesday write', mask: maskFromWeekdays([3])),
          _habit(4, 'Starts Friday', start: _day(17)),
        ],
      );
      await h.pump(tester);

      expect(find.text('Daily read'), findsOneWidget);
      expect(find.text('Wednesday write'), findsOneWidget);
      expect(find.text('Monday run'), findsNothing);
      expect(find.text('Starts Friday'), findsNothing);
    });

    testWidgets('paused and archived habits are not in the daily list', (
      tester,
    ) async {
      final h = _Harness(
        habits: [
          _habit(1, 'Active one'),
          _habit(2, 'Paused one', active: false),
          _habit(3, 'Archived one', archived: true),
        ],
      );
      await h.pump(tester);

      expect(find.text('Active one'), findsOneWidget);
      expect(find.text('Paused one'), findsNothing);
      expect(find.text('Archived one'), findsNothing);
    });

    testWidgets('one tap completes a habit and updates the summary', (
      tester,
    ) async {
      final h = _Harness(habits: [_habit(1, 'Read'), _habit(2, 'Stretch')]);
      await h.pump(tester);

      expect(find.text('0 of 2 done'), findsOneWidget);
      await _toggle(tester, 'today-habit-1');
      expect(_checked(tester, 'today-habit-1'), isTrue);
      expect(find.text('1 of 2 done'), findsOneWidget);
      expect(h.habits.completions[1], {_day(15)});

      await _toggle(tester, 'today-habit-1');
      expect(find.text('0 of 2 done'), findsOneWidget);
      expect(h.habits.completions[1], isEmpty);
    });

    testWidgets('shows a subtle streak only from two in a row', (tester) async {
      final h = _Harness(
        habits: [
          _habit(1, 'Streaky', start: _day(10)),
          _habit(2, 'Just one', start: _day(10)),
        ],
      );
      for (final d in [13, 14]) {
        await h.habits.setCompleted(1, _day(d), completed: true);
      }
      await h.habits.setCompleted(2, _day(14), completed: true);
      await h.pump(tester);

      // Habit 1 has Mon and Tue done, and today is pending: streak 2.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('today-habit-1')),
          matching: find.byIcon(Icons.local_fire_department_outlined),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('today-habit-1')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
      // Habit 2 has a single completion. No streak marker.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('today-habit-2')),
          matching: find.byIcon(Icons.local_fire_department_outlined),
        ),
        findsNothing,
      );
    });

    testWidgets('routine steps are checked one tap at a time', (tester) async {
      final h = _Harness();
      final r = await h.routines.addRoutine(
        name: 'Morning start',
        kind: RoutineKind.morning,
      );
      final water = await h.routines.addStep(r, 'Drink water');
      await h.routines.addStep(r, 'Stretch');
      await h.pump(tester);

      expect(find.text('Morning start'), findsOneWidget);
      expect(find.text('0 of 2 steps'), findsOneWidget);
      await _toggle(tester, 'today-step-$water');
      expect(find.text('1 of 2 steps'), findsOneWidget);
      await _toggle(tester, 'today-step-${water + 1}');
      expect(find.text('Done for today'), findsOneWidget);
    });

    testWidgets('routines do not change the daily progress figure', (
      tester,
    ) async {
      final h = _Harness(habits: [_habit(1, 'Read')]);
      final r = await h.routines.addRoutine(
        name: 'Evening',
        kind: RoutineKind.evening,
      );
      final step = await h.routines.addStep(r, 'Tidy');
      await h.pump(tester);

      expect(find.text('0 of 1 done'), findsOneWidget);
      await _toggle(tester, 'today-step-$step');
      expect(find.text('0 of 1 done'), findsOneWidget);
    });

    testWidgets('overdue priorities are marked and listed first', (
      tester,
    ) async {
      final h = _Harness(
        priorities: [
          _priority(1, 'Planned today', _day(15)),
          _priority(2, 'Missed yesterday', _day(14)),
        ],
      );
      await h.pump(tester);

      expect(find.text('1 overdue priority'), findsOneWidget);
      expect(find.text('Overdue'), findsOneWidget);
      final overdueY = tester.getTopLeft(find.text('Missed yesterday')).dy;
      final todayY = tester.getTopLeft(find.text('Planned today')).dy;
      expect(overdueY, lessThan(todayY));
    });

    testWidgets('priorities complete with one tap', (tester) async {
      final h = _Harness(priorities: [_priority(1, 'Ship it', _day(15))]);
      await h.pump(tester);

      await _toggle(tester, 'today-priority-1');
      expect(h.priorities.items.single.isCompleted, isTrue);
      expect(find.text('1 of 1 done'), findsOneWidget);
    });
  });

  group('Dashboard link', () {
    testWidgets('the dashboard lists only scheduled habits', (tester) async {
      final h = _Harness(
        habits: [
          _habit(1, 'Daily read'),
          _habit(2, 'Monday run', mask: maskFromWeekdays([1])),
          _habit(3, 'Paused one', active: false),
        ],
      );
      await h.pumpApp(tester);

      expect(find.text('Daily read'), findsOneWidget);
      expect(find.text('Monday run'), findsNothing);
      expect(find.text('Paused one'), findsNothing);
    });

    testWidgets('a habit completed in Discipline shows on the dashboard', (
      tester,
    ) async {
      final h = _Harness(habits: [_habit(1, 'Read'), _habit(2, 'Stretch')]);
      await h.pumpApp(tester);
      expect(find.text('0/2'), findsOneWidget);

      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discipline'));
      await tester.pumpAndSettle();
      expect(find.text('Wednesday, 15 January'), findsOneWidget);

      await _toggle(tester, 'today-habit-1');
      final NavigatorState nav = tester.state(find.byType(Navigator));
      nav.pop();
      await tester.pumpAndSettle();

      expect(find.text('Good morning.'), findsOneWidget);
      expect(find.text('1/2'), findsOneWidget);
    });

    testWidgets('a priority added in Discipline shows on the dashboard', (
      tester,
    ) async {
      final h = _Harness();
      await h.pumpApp(tester);

      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discipline'));
      await tester.pumpAndSettle();

      await _openTab(tester, 'Priorities');
      await _tap(tester, find.byTooltip('Add priority'));
      await tester.enterText(_field('Title'), 'File taxes');
      await _tapText(tester, 'High');
      await _tap(tester, find.widgetWithText(FilledButton, 'Add priority'));

      final NavigatorState nav = tester.state(find.byType(Navigator));
      nav.pop();
      await tester.pumpAndSettle();
      expect(find.text('File taxes'), findsOneWidget);
    });
  });

  group('Habits', () {
    testWidgets('groups active, paused and archived habits', (tester) async {
      final h = _Harness(
        habits: [
          _habit(
            1,
            'Lift',
            mask: maskFromWeekdays([1, 3, 5]),
            category: HabitCategory.health,
          ),
          _habit(2, 'Journal', active: false),
          _habit(3, 'Old habit', archived: true),
        ],
      );
      await h.pump(tester, section: DisciplineSection.habits);

      expect(find.text('Active'), findsOneWidget);
      expect(find.text('Mon, Wed, Fri · Health'), findsOneWidget);
      expect(find.text('Paused'), findsWidgets);
      expect(find.text('Journal'), findsOneWidget);
      expect(find.text('Archived (1)'), findsOneWidget);

      await _tapText(tester, 'Archived (1)');
      expect(find.text('Old habit'), findsOneWidget);
    });

    testWidgets('empty state offers to add a habit', (tester) async {
      await _Harness().pump(tester, section: DisciplineSection.habits);
      expect(
        find.text('No habits yet. Start with one you can do daily.'),
        findsOneWidget,
      );
      await _tapText(tester, 'Add habit');
      expect(find.text('Frequency'), findsOneWidget);
    });

    testWidgets('adds a habit on selected days with a start date', (
      tester,
    ) async {
      final h = _Harness();
      await h.pump(tester, section: DisciplineSection.habits);

      await _tap(tester, find.byTooltip('Add habit'));
      await tester.enterText(_field('Name'), 'Swim');
      await _tapText(tester, 'Health');
      await _tapText(tester, 'Selected days');
      await _tapText(tester, 'Tue');
      await _tapText(tester, 'Thu');
      await _tap(tester, find.widgetWithText(FilledButton, 'Add habit'));

      final saved = h.habits.habits.single;
      expect(saved.name, 'Swim');
      expect(saved.category, HabitCategory.health);
      expect(saved.weekdayMask, maskFromWeekdays([2, 4]));
      expect(saved.startDate, _day(15));
      expect(find.text('Tue, Thu · Health'), findsOneWidget);
    });

    testWidgets('selected days needs at least one day', (tester) async {
      final h = _Harness();
      await h.pump(tester, section: DisciplineSection.habits);

      await _tap(tester, find.byTooltip('Add habit'));
      await tester.enterText(_field('Name'), 'Swim');
      await _tapText(tester, 'Selected days');
      await _tap(tester, find.widgetWithText(FilledButton, 'Add habit'));

      expect(find.text('Select at least one day.'), findsOneWidget);
      expect(h.habits.habits, isEmpty);
    });

    testWidgets('a habit needs a name', (tester) async {
      final h = _Harness();
      await h.pump(tester, section: DisciplineSection.habits);
      await _tap(tester, find.byTooltip('Add habit'));
      await _tap(tester, find.widgetWithText(FilledButton, 'Add habit'));
      expect(find.text('Enter a habit name'), findsOneWidget);
      expect(h.habits.habits, isEmpty);
    });

    testWidgets('pause hides it from Today and resume brings it back', (
      tester,
    ) async {
      final h = _Harness(habits: [_habit(1, 'Read')]);
      await h.pump(tester);

      await _tap(tester, find.byKey(const ValueKey('today-habit-1')));
      await _tapText(tester, 'Pause habit');
      expect(find.text('Read'), findsNothing);
      expect(h.habits.habits.single.isActive, isFalse);

      await _openTab(tester, 'Habits');
      expect(find.text('Paused'), findsWidgets);
      await _tapText(tester, 'Read');
      await _tap(tester, find.byTooltip('Edit habit'));
      await _tapText(tester, 'Resume habit');
      expect(h.habits.habits.single.isActive, isTrue);

      await _back(tester);
      await _openTab(tester, 'Today');
      expect(find.text('Read'), findsOneWidget);
    });

    testWidgets('archive asks first, keeps history and can be restored', (
      tester,
    ) async {
      final h = _Harness(habits: [_habit(1, 'Read')]);
      await h.habits.setCompleted(1, _day(14), completed: true);
      await h.pump(tester);

      await _tap(tester, find.byKey(const ValueKey('today-habit-1')));
      await _tapText(tester, 'Archive habit');
      expect(find.text('Archive habit?'), findsOneWidget);
      await _tap(tester, find.widgetWithText(TextButton, 'Archive'));

      expect(find.text('Read'), findsNothing);
      expect(h.habits.habits.single.isArchived, isTrue);
      expect(h.habits.completions[1], {_day(14)});

      await _openTab(tester, 'Habits');
      await _tapText(tester, 'Archived (1)');
      await _tapText(tester, 'Read');
      await _tap(tester, find.byTooltip('Edit habit'));
      await _tapText(tester, 'Restore habit');
      expect(h.habits.habits.single.isArchived, isFalse);
    });

    testWidgets('detail page shows streaks, completion and missed days', (
      tester,
    ) async {
      final h = _Harness(habits: [_habit(1, 'Read', start: _day(10))]);
      // Fri 10, Sat 11 done. Sun 12 missed. Mon 13, Tue 14 done.
      for (final d in [10, 11, 13, 14]) {
        await h.habits.setCompleted(1, _day(d), completed: true);
      }
      await h.pump(tester, page: const HabitDetailPage(habitId: 1));

      expect(find.text('Consistency'), findsOneWidget);
      // 4 of 6 scheduled days through today.
      expect(find.text('67%'), findsOneWidget);
      expect(find.text('Missed days'), findsOneWidget);
      expect(find.text('Recently missed'), findsOneWidget);
      expect(find.text('Sunday, 12 January'), findsOneWidget);
    });

    testWidgets('detail history toggles a past day', (tester) async {
      final h = _Harness(habits: [_habit(1, 'Read', start: _day(10))]);
      await h.pump(tester, page: const HabitDetailPage(habitId: 1));

      final history = find.ancestor(
        of: find.text('History'),
        matching: find.byType(Column),
      );
      final cell = find.descendant(
        of: history.first,
        matching: find.text('13'),
      );
      await _tap(tester, cell);
      expect(h.habits.completions[1], {_day(13)});
      await _tap(tester, cell);
      expect(h.habits.completions[1], isEmpty);
    });

    testWidgets('detail history ignores unscheduled days', (tester) async {
      final h = _Harness(
        habits: [
          _habit(1, 'Lift', mask: maskFromWeekdays([1, 3])),
        ],
      );
      await h.pump(tester, page: const HabitDetailPage(habitId: 1));

      final history = find.ancestor(
        of: find.text('History'),
        matching: find.byType(Column),
      );
      // Tuesday 14th is not scheduled.
      await _tap(
        tester,
        find.descendant(of: history.first, matching: find.text('14')),
      );
      expect(h.habits.completions[1] ?? {}, isEmpty);
    });
  });

  group('Routines', () {
    testWidgets('empty state offers to add a routine', (tester) async {
      await _Harness().pump(tester, section: DisciplineSection.routines);
      expect(find.textContaining('A routine is an ordered list'), findsOne);
      expect(find.text('Add routine'), findsWidgets);
    });

    testWidgets('adds a routine, adds steps and reorders them', (tester) async {
      final h = _Harness();
      await h.pump(tester, section: DisciplineSection.routines);

      await _tap(tester, find.byTooltip('Add routine'));
      await tester.enterText(_field('Name'), 'Wind down');
      await _tapText(tester, 'Evening');
      await _tap(tester, find.widgetWithText(FilledButton, 'Add routine'));
      expect(find.text('Wind down'), findsOneWidget);
      expect(find.text('No steps yet'), findsOneWidget);

      await _tapText(tester, 'Wind down');
      for (final s in ['Dim lights', 'Read', 'Sleep']) {
        await _tapText(tester, 'Add step');
        await tester.enterText(_field('Step'), s);
        await _tap(tester, find.widgetWithText(FilledButton, 'Add step'));
      }
      List<String> order() => [
        for (final e in tester.widgetList<Text>(
          find.descendant(
            of: find.byWidgetPredicate(
              (w) => w.key is ValueKey && '${w.key}'.contains('step-'),
            ),
            matching: find.byType(Text),
          ),
        ))
          if (e.data != null && int.tryParse(e.data!) == null) e.data!,
      ];
      expect(order(), ['Dim lights', 'Read', 'Sleep']);

      // Move "Sleep" up, then "Dim lights" down.
      await _tap(tester, find.byTooltip('Move up').last);
      expect(order(), ['Dim lights', 'Sleep', 'Read']);
      await _tap(tester, find.byTooltip('Move down').first);
      expect(order(), ['Sleep', 'Dim lights', 'Read']);

      // The saved order is what Today shows.
      final days = await h.routines.watchForDay(_now).first;
      expect(days.single.steps.map((s) => s.step.title), [
        'Sleep',
        'Dim lights',
        'Read',
      ]);
    });

    testWidgets('the first step cannot move up and the last cannot move down', (
      tester,
    ) async {
      final h = _Harness();
      final r = await h.routines.addRoutine(
        name: 'M',
        kind: RoutineKind.morning,
      );
      await h.routines.addStep(r, 'A');
      await h.routines.addStep(r, 'B');
      await h.pump(tester, section: DisciplineSection.routines);
      await _tapText(tester, 'M');

      final up = tester.widgetList<IconButton>(
        find.widgetWithIcon(IconButton, Icons.arrow_upward),
      );
      final down = tester.widgetList<IconButton>(
        find.widgetWithIcon(IconButton, Icons.arrow_downward),
      );
      expect(up.first.onPressed, isNull);
      expect(up.last.onPressed, isNotNull);
      expect(down.first.onPressed, isNotNull);
      expect(down.last.onPressed, isNull);
    });

    testWidgets('edits and removes a step, after asking', (tester) async {
      final h = _Harness();
      final r = await h.routines.addRoutine(
        name: 'M',
        kind: RoutineKind.morning,
      );
      await h.routines.addStep(r, 'Run');
      await h.pump(tester, section: DisciplineSection.routines);
      await _tapText(tester, 'M');

      await _tap(tester, find.byTooltip('Step options'));
      await _tapText(tester, 'Edit step');
      await tester.enterText(_field('Step'), 'Jog');
      await _tap(tester, find.widgetWithText(FilledButton, 'Save changes'));
      expect(find.text('Jog'), findsOneWidget);

      await _tap(tester, find.byTooltip('Step options'));
      await _tapText(tester, 'Remove step');
      expect(find.text('Remove step?'), findsOneWidget);
      await _tap(tester, find.widgetWithText(TextButton, 'Remove'));
      expect(find.text('Jog'), findsNothing);
      expect(find.text('No steps yet. Add the first one.'), findsOneWidget);
    });

    testWidgets('a step needs text', (tester) async {
      final h = _Harness();
      await h.routines.addRoutine(name: 'M', kind: RoutineKind.morning);
      await h.pump(tester, section: DisciplineSection.routines);
      await _tapText(tester, 'M');
      await _tapText(tester, 'Add step');
      await _tap(tester, find.widgetWithText(FilledButton, 'Add step'));
      expect(find.text('Enter a step'), findsOneWidget);
    });

    testWidgets('shows seven days of completion', (tester) async {
      final h = _Harness();
      final r = await h.routines.addRoutine(
        name: 'M',
        kind: RoutineKind.morning,
      );
      final a = await h.routines.addStep(r, 'A');
      await h.routines.setStepCompleted(a, _day(14), completed: true);
      await h.pump(tester, section: DisciplineSection.routines);
      await _tapText(tester, 'M');
      expect(find.text('Last 7 days'), findsOneWidget);
    });
  });

  group('Priorities', () {
    testWidgets('groups overdue, today, upcoming and completed', (
      tester,
    ) async {
      final h = _Harness(
        priorities: [
          _priority(1, 'Old task', _day(10)),
          _priority(2, 'Do now', _day(15), level: PriorityLevel.high),
          _priority(3, 'Next week', _day(20)),
          _priority(4, 'Finished', _day(14), done: true),
        ],
      );
      await h.pump(tester, section: DisciplineSection.priorities);

      for (final g in ['Overdue', 'Today', 'Upcoming', 'Completed']) {
        expect(find.text(g), findsWidgets, reason: g);
      }
      expect(find.text('Old task'), findsOneWidget);
      expect(find.text('Do now'), findsOneWidget);
      expect(find.textContaining('Work · High'), findsOneWidget);
      expect(find.text('Next week'), findsOneWidget);
      expect(find.text('Finished'), findsOneWidget);
    });

    testWidgets('a completed priority is never overdue', (tester) async {
      final h = _Harness(
        priorities: [_priority(1, 'Done long ago', _day(2), done: true)],
      );
      await h.pump(tester, section: DisciplineSection.priorities);
      expect(find.text('Overdue'), findsNothing);
    });

    testWidgets('does not roll an unfinished priority forward', (tester) async {
      final h = _Harness(priorities: [_priority(1, 'Old task', _day(14))]);
      await h.pump(tester, section: DisciplineSection.priorities);
      expect(find.textContaining('Planned 14 Jan'), findsOneWidget);
      expect(h.priorities.items.single.date, _day(14));
    });

    testWidgets('empty state offers to add one', (tester) async {
      await _Harness().pump(tester, section: DisciplineSection.priorities);
      expect(
        find.text('No priorities yet. Pick what matters today.'),
        findsOneWidget,
      );
    });

    testWidgets('adds with description, level and category', (tester) async {
      final h = _Harness();
      await h.pump(tester, section: DisciplineSection.priorities);

      await _tap(tester, find.byTooltip('Add priority'));
      await tester.enterText(_field('Title'), 'Write report');
      await tester.enterText(_field('Description (optional)'), 'Section 2');
      await _tapText(tester, 'High');
      await _tapText(tester, 'Learning');
      await _tap(tester, find.widgetWithText(FilledButton, 'Add priority'));

      final p = h.priorities.items.single;
      expect(p.title, 'Write report');
      expect(p.description, 'Section 2');
      expect(p.level, PriorityLevel.high);
      expect(p.category, PriorityCategory.learning);
      expect(p.date, _day(15));
      expect(p.dueDate, isNull);
    });

    testWidgets('editing the planned day moves an overdue priority', (
      tester,
    ) async {
      final h = _Harness(priorities: [_priority(1, 'Old task', _day(14))]);
      await h.pump(tester, section: DisciplineSection.priorities);

      await _tap(tester, find.byKey(const ValueKey('priority-row-1')));
      await _tap(tester, find.widgetWithText(InputDecorator, 'Planned day'));
      await _tapText(tester, '16');
      await _tapText(tester, 'OK');
      await _tap(tester, find.widgetWithText(FilledButton, 'Save changes'));

      expect(h.priorities.items.single.date, _day(16));
      expect(find.text('Overdue'), findsNothing);
      expect(find.text('Upcoming'), findsOneWidget);
    });

    testWidgets('edits and deletes after asking', (tester) async {
      final h = _Harness(priorities: [_priority(1, 'Old task', _day(15))]);
      await h.pump(tester, section: DisciplineSection.priorities);

      await _tap(tester, find.byKey(const ValueKey('priority-row-1')));
      await tester.enterText(_field('Title'), 'New title');
      await _tapText(tester, 'Low');
      await _tap(tester, find.widgetWithText(FilledButton, 'Save changes'));
      expect(h.priorities.items.single.title, 'New title');
      expect(h.priorities.items.single.level, PriorityLevel.low);

      await _tap(tester, find.byKey(const ValueKey('priority-row-1')));
      await _tapText(tester, 'Delete priority');
      expect(find.text('Delete priority?'), findsOneWidget);
      await _tap(tester, find.widgetWithText(TextButton, 'Delete'));
      expect(h.priorities.items, isEmpty);
    });

    testWidgets('a title is required', (tester) async {
      final h = _Harness();
      await h.pump(tester, section: DisciplineSection.priorities);
      await _tap(tester, find.byTooltip('Add priority'));
      await _tap(tester, find.widgetWithText(FilledButton, 'Add priority'));
      expect(find.text('Enter a title'), findsOneWidget);
    });
  });

  group('Goals', () {
    testWidgets('empty state offers to add a goal', (tester) async {
      await _Harness().pump(tester, section: DisciplineSection.goals);
      expect(
        find.text('No goals yet. Set one long-term goal to work toward.'),
        findsOneWidget,
      );
    });

    testWidgets('adds a goal with a target date', (tester) async {
      final h = _Harness();
      await h.pump(tester, section: DisciplineSection.goals);

      await _tap(tester, find.byTooltip('Add goal'));
      await tester.enterText(_field('Goal'), 'Run a half marathon');
      await _tap(
        tester,
        find.widgetWithText(InputDecorator, 'Target date (optional)'),
      );
      await _tapText(tester, 'OK');
      await _tap(tester, find.widgetWithText(FilledButton, 'Add goal'));

      final g = h.goals.goals.single;
      expect(g.title, 'Run a half marathon');
      expect(g.targetDate, isNotNull);
      expect(find.text('Run a half marathon'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);
    });

    testWidgets('manual progress is validated from 0 to 100', (tester) async {
      final h = _Harness(goals: const [PersonalGoal(id: 1, title: 'Learn')]);
      await h.pump(tester, section: DisciplineSection.goals);
      await _tapText(tester, 'Learn');

      await _tapText(tester, 'Set progress');
      await tester.enterText(_field('Progress'), '150');
      await _tap(tester, find.widgetWithText(FilledButton, 'Save progress'));
      expect(find.text('Progress must be 0 to 100'), findsOneWidget);
      expect(h.goals.goals.single.manualProgress, 0);

      await tester.enterText(_field('Progress'), '');
      await _tap(tester, find.widgetWithText(FilledButton, 'Save progress'));
      expect(find.text('Enter a whole number from 0 to 100'), findsOneWidget);

      await tester.enterText(_field('Progress'), '40');
      await _tap(tester, find.widgetWithText(FilledButton, 'Save progress'));
      expect(h.goals.goals.single.manualProgress, 40);
      expect(find.text('40%'), findsOneWidget);
      expect(find.text('set by you'), findsOneWidget);
    });

    testWidgets('milestones drive progress and replace the manual value', (
      tester,
    ) async {
      final h = _Harness(
        goals: const [PersonalGoal(id: 1, title: 'Learn', manualProgress: 80)],
      );
      await h.pump(tester, section: DisciplineSection.goals);
      await _tapText(tester, 'Learn');
      expect(find.text('80%'), findsOneWidget);

      for (final m in ['Basics', 'Practice', 'Exam']) {
        await _tapText(tester, 'Add');
        await tester.enterText(_field('Milestone'), m);
        await _tap(tester, find.widgetWithText(FilledButton, 'Add milestone'));
      }
      expect(find.text('0%'), findsOneWidget);
      expect(find.text('from milestones'), findsOneWidget);
      expect(find.text('Set progress'), findsNothing);

      final first = h.goals.goals.single.milestones.first.id;
      await _toggle(tester, 'milestone-$first');
      expect(find.text('33%'), findsOneWidget);

      for (final m in h.goals.goals.single.milestones.skip(1)) {
        await _toggle(tester, 'milestone-${m.id}');
      }
      expect(find.text('100%'), findsOneWidget);
    });

    testWidgets('marks a goal past its target date', (tester) async {
      final h = _Harness(
        goals: [PersonalGoal(id: 1, title: 'Late goal', targetDate: _day(1))],
      );
      await h.pump(tester, section: DisciplineSection.goals);
      expect(find.text('Past target'), findsOneWidget);
    });

    testWidgets('an achieved goal is not marked past target', (tester) async {
      final h = _Harness(
        goals: [
          PersonalGoal(
            id: 1,
            title: 'Done goal',
            targetDate: _day(1),
            manualProgress: 100,
          ),
        ],
      );
      await h.pump(tester, section: DisciplineSection.goals);
      expect(find.text('Achieved'), findsOneWidget);
      expect(find.text('Past target'), findsNothing);
    });

    testWidgets('edits a milestone and deletes one after asking', (
      tester,
    ) async {
      final h = _Harness(
        goals: const [
          PersonalGoal(
            id: 1,
            title: 'Learn',
            milestones: [
              GoalMilestone(
                id: 7,
                goalId: 1,
                title: 'Basics',
                isCompleted: false,
                sortOrder: 0,
              ),
            ],
          ),
        ],
      );
      await h.pump(tester, section: DisciplineSection.goals);
      await _tapText(tester, 'Learn');

      await _tapText(tester, 'Basics');
      await _tapText(tester, 'Edit milestone');
      await tester.enterText(_field('Milestone'), 'Fundamentals');
      await _tap(tester, find.widgetWithText(FilledButton, 'Save changes'));
      expect(find.text('Fundamentals'), findsOneWidget);

      await _tapText(tester, 'Fundamentals');
      await _tapText(tester, 'Delete milestone');
      await _tap(tester, find.widgetWithText(TextButton, 'Delete'));
      expect(h.goals.goals.single.milestones, isEmpty);
    });

    testWidgets('archiving a goal asks first and returns to the list', (
      tester,
    ) async {
      final h = _Harness(goals: const [PersonalGoal(id: 1, title: 'Learn')]);
      await h.pump(tester, section: DisciplineSection.goals);
      await _tapText(tester, 'Learn');
      await _tapText(tester, 'Archive goal');
      await _tap(tester, find.widgetWithText(TextButton, 'Archive'));
      expect(h.goals.goals, isEmpty);
      expect(
        find.text('No goals yet. Set one long-term goal to work toward.'),
        findsOneWidget,
      );
    });
  });

  group('Insights', () {
    testWidgets('empty state with no history', (tester) async {
      await _Harness().pump(tester, section: DisciplineSection.insights);
      expect(find.textContaining('Insights appear once you have'), findsOne);
    });

    testWidgets(
      'shows the weekly summary, trend, consistency and missed days',
      (tester) async {
        final h = _Harness(
          habits: [_habit(1, 'Read', start: _day(1))],
          priorities: [
            _priority(1, 'A', _day(13), done: true),
            _priority(2, 'B', _day(14)),
          ],
        );
        for (final d in [13, 15]) {
          await h.habits.setCompleted(1, _day(d), completed: true);
        }
        await h.pump(tester, section: DisciplineSection.insights);

        expect(find.text('This week'), findsOneWidget);
        expect(find.text('13 Jan to 19 Jan'), findsOneWidget);
        expect(find.text('2/3'), findsOneWidget); // Habits done this week
        expect(find.text('67%'), findsWidgets);
        expect(find.text('1/2'), findsOneWidget); // Priorities done
        expect(find.text('Weekly trend'), findsOneWidget);
        expect(find.text('Habit consistency'), findsOneWidget);
        expect(find.text('Missed days'), findsWidgets);
        expect(find.text('Yesterday'), findsOneWidget); // Tue 14 was missed
      },
    );

    testWidgets('does not count unscheduled days as missed', (tester) async {
      final h = _Harness(
        habits: [
          _habit(1, 'Lift', mask: maskFromWeekdays([1, 3]), start: _day(13)),
        ],
      );
      await h.habits.setCompleted(1, _day(13), completed: true);
      await h.habits.setCompleted(1, _day(15), completed: true);
      await h.pump(tester, section: DisciplineSection.insights);
      expect(find.text('Nothing missed in the last 14 days.'), findsOneWidget);
    });
  });

  group('themes and layout', () {
    Future<void> everyTab(
      WidgetTester tester,
      ThemeMode mode, {
      Size size = const Size(900, 2400),
    }) async {
      final h = _Harness(
        habits: [
          _habit(1, 'Read twenty pages of a long book every single evening'),
          _habit(2, 'Lift', mask: maskFromWeekdays([1, 3, 5])),
          _habit(3, 'Paused', active: false),
          _habit(4, 'Archived', archived: true),
        ],
        priorities: [
          _priority(1, 'Overdue item with a fairly long title', _day(10)),
          _priority(2, 'Today item', _day(15), level: PriorityLevel.high),
          _priority(3, 'Later item', _day(20), due: _day(22)),
        ],
        goals: [
          PersonalGoal(
            id: 1,
            title: 'A long term goal with a long name to wrap on phones',
            targetDate: _day(1),
            manualProgress: 40,
          ),
        ],
      );
      for (final d in [13, 14]) {
        await h.habits.setCompleted(1, _day(d), completed: true);
      }
      final r = await h.routines.addRoutine(
        name: 'Morning routine',
        kind: RoutineKind.morning,
      );
      await h.routines.addStep(r, 'Drink a full glass of water');
      await h.routines.addStep(r, 'Stretch');

      await h.pump(tester, mode: mode, size: size);
      for (final s in DisciplineSection.values) {
        await _openTab(tester, s.label);
        expect(tester.takeException(), isNull, reason: s.label);
      }

      await _openTab(tester, 'Habits');
      await _tapText(tester, 'Archived (1)');
      expect(tester.takeException(), isNull);
      await _tapText(tester, 'Lift');
      expect(find.byType(HabitDetailPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    }

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('every tab renders in $mode', (tester) async {
        await everyTab(tester, mode);
      });
    }

    testWidgets('fits a narrow phone with large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await everyTab(tester, ThemeMode.light, size: const Size(360, 740));
    });

    testWidgets('sheets fit a narrow phone with large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final h = _Harness(habits: [_habit(1, 'Read')]);
      await h.pump(tester, size: const Size(360, 740));

      await _tap(tester, find.byKey(const ValueKey('today-habit-1')));
      expect(tester.takeException(), isNull);
      await _back(tester);

      await _tap(tester, find.byTooltip('Add'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('dark theme: habit and priority sheets render', (tester) async {
      final h = _Harness(
        habits: [_habit(1, 'Read')],
        priorities: [_priority(1, 'Plan', _day(15))],
      );
      await h.pump(tester, mode: ThemeMode.dark);
      await _tap(tester, find.byKey(const ValueKey('today-habit-1')));
      expect(find.text('Edit habit'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
