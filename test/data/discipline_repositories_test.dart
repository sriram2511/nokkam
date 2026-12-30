import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nokkam/data/database/app_database.dart';
import 'package:nokkam/data/repositories/drift_discipline_repositories.dart';
import 'package:nokkam/domain/models/habit.dart';
import 'package:nokkam/domain/models/priority.dart';
import 'package:nokkam/domain/models/routine.dart';

import '../helpers/legacy_health_schema.dart';
import '../helpers/legacy_schema.dart';

DateTime day(int d) => DateTime(2025, 1, d);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  group('migration from schema 4', () {
    // 2025-01-10 23:30 local time. The backfilled start date must be the
    // local day, not the UTC day.
    final created = DateTime(2025, 1, 10, 23, 30);
    final createdSeconds = created.millisecondsSinceEpoch ~/ 1000;

    Future<AppDatabase> openLegacy() async {
      final upgraded = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            legacyHabitTablesSql.forEach(raw.execute);
            legacyHealthTablesSql.forEach(raw.execute);
            // A real schema 4 database also has foods (created in schema 3).
            // Schema 8 adds a column to it, so the table must exist.
            raw.execute(
              'CREATE TABLE foods (id INTEGER PRIMARY KEY, name TEXT)',
            );
            raw.execute(
              "INSERT INTO habits (id, name, description, created_at) "
              "VALUES (1, 'Read', 'Ten pages', $createdSeconds)",
            );
            raw.execute(
              "INSERT INTO habits (id, name, created_at, archived_at) "
              "VALUES (2, 'Old habit', $createdSeconds, $createdSeconds)",
            );
            raw.execute(
              "INSERT INTO habit_completions (habit_id, date) "
              "VALUES (1, '2025-01-11'), (1, '2025-01-12'), (2, '2025-01-11')",
            );
            raw.execute(
              "INSERT INTO priorities (id, title, category, date, "
              "is_completed, completed_at) "
              "VALUES (1, 'Ship', 'work', '2025-01-12', 1, $createdSeconds), "
              "(2, 'Pay rent', 'personal', '2025-01-13', 0, NULL)",
            );
            raw.execute('PRAGMA user_version = 4');
          },
        ),
      );
      addTearDown(upgraded.close);
      return upgraded;
    }

    test(
      'keeps habits and gives them a daily schedule and start date',
      () async {
        final upgraded = await openLegacy();
        final habits = await DriftHabitRepository(upgraded).watchHabits().first;

        expect(habits, hasLength(2));
        final read = habits.firstWhere((h) => h.id == 1);
        expect(read.name, 'Read');
        expect(read.description, 'Ten pages');
        expect(read.weekdayMask, allWeekdays);
        expect(read.isDaily, isTrue);
        expect(read.category, HabitCategory.other);
        expect(read.isActive, isTrue);
        expect(read.isArchived, isFalse);
        expect(read.startDate, DateTime(2025, 1, 10));
      },
    );

    test('archived habits stay archived', () async {
      final upgraded = await openLegacy();
      final habits = await DriftHabitRepository(upgraded).watchHabits().first;
      final old = habits.firstWhere((h) => h.id == 2);
      expect(old.isArchived, isTrue);
      expect(old.startDate, DateTime(2025, 1, 10));
    });

    test('keeps every completion untouched', () async {
      final upgraded = await openLegacy();
      final repo = DriftHabitRepository(upgraded);
      final all = await repo.watchCompletions().first;
      expect(all[1], {day(11), day(12)});
      expect(all[2], {day(11)});
      // Day lists still work for a listed habit.
      final entries = await repo.watchEntriesForDay(day(11)).first;
      expect(entries.single.habit.id, 1);
      expect(entries.single.completed, isTrue);
    });

    test('keeps priorities and adds defaults for the new fields', () async {
      final upgraded = await openLegacy();
      final repo = DriftPriorityRepository(upgraded);
      final all = await repo.watchAll().first;
      expect(all, hasLength(2));

      final ship = all.firstWhere((p) => p.id == 1);
      expect(ship.title, 'Ship');
      expect(ship.category, PriorityCategory.work);
      expect(ship.isCompleted, isTrue);
      expect(ship.date, day(12));
      expect(ship.level, PriorityLevel.medium);
      expect(ship.description, isNull);
      expect(ship.dueDate, isNull);
    });

    test('creates the new tables and they work', () async {
      final upgraded = await openLegacy();
      final id = await DriftRoutineRepository(upgraded)
          .addRoutine(name: 'Morning', kind: RoutineKind.morning);
      expect(id, greaterThan(0));
      final goal = await DriftPersonalGoalRepository(upgraded)
          .addGoal(title: 'Run a marathon');
      expect(goal, greaterThan(0));
    });
  });

  group('habits', () {
    test('new habits store category, schedule and start date', () async {
      final repo = DriftHabitRepository(db);
      final id = await repo.addHabit(
        name: ' Lift ',
        description: ' Legs ',
        category: HabitCategory.health,
        weekdayMask: maskFromWeekdays([1, 3, 5]),
        startDate: day(13),
      );
      final h = (await repo.watchHabits().first).single;
      expect(h.id, id);
      expect(h.name, 'Lift');
      expect(h.description, 'Legs');
      expect(h.category, HabitCategory.health);
      expect(h.weekdayMask, maskFromWeekdays([1, 3, 5]));
      expect(h.startDate, day(13));
    });

    test('rejects an empty or out of range weekday mask', () async {
      final repo = DriftHabitRepository(db);
      expect(
        () => repo.addHabit(name: 'X', weekdayMask: 0),
        throwsArgumentError,
      );
      expect(
        () => repo.addHabit(name: 'X', weekdayMask: 200),
        throwsArgumentError,
      );
    });

    test('the day list holds only habits scheduled that day', () async {
      final repo = DriftHabitRepository(db);
      await repo.addHabit(
        name: 'MWF',
        weekdayMask: maskFromWeekdays([1, 3, 5]),
        startDate: day(1),
      );
      await repo.addHabit(name: 'Daily', startDate: day(1));
      await repo.addHabit(name: 'Later', startDate: day(20));

      final monday = await repo.watchEntriesForDay(day(13)).first;
      expect(monday.map((e) => e.habit.name), ['MWF', 'Daily']);
      final tuesday = await repo.watchEntriesForDay(day(14)).first;
      expect(tuesday.map((e) => e.habit.name), ['Daily']);
      final afterStart = await repo.watchEntriesForDay(day(20)).first;
      expect(afterStart.map((e) => e.habit.name), contains('Later'));
    });

    test('update keeps schedule fields that are not supplied', () async {
      final repo = DriftHabitRepository(db);
      final id = await repo.addHabit(
        name: 'A',
        category: HabitCategory.work,
        weekdayMask: maskFromWeekdays([2]),
        startDate: day(5),
      );
      await repo.updateHabit(id, name: 'B');
      final h = (await repo.watchHabits().first).single;
      expect(h.name, 'B');
      expect(h.category, HabitCategory.work);
      expect(h.weekdayMask, maskFromWeekdays([2]));
      expect(h.startDate, day(5));

      await repo.updateHabit(
        id,
        name: 'B',
        category: HabitCategory.learning,
        weekdayMask: allWeekdays,
        startDate: day(6),
      );
      final u = (await repo.watchHabits().first).single;
      expect(u.category, HabitCategory.learning);
      expect(u.isDaily, isTrue);
      expect(u.startDate, day(6));
    });

    test(
      'pause hides the habit and resume brings it back with history',
      () async {
        final repo = DriftHabitRepository(db);
        final id = await repo.addHabit(name: 'Run', startDate: day(1));
        await repo.setCompleted(id, day(13), completed: true);

        await repo.setActive(id, active: false);
        expect(await repo.watchEntriesForDay(day(13)).first, isEmpty);
        var h = (await repo.watchHabits().first).single;
        expect(h.isActive, isFalse);
        expect(h.isArchived, isFalse);
        expect((await repo.watchCompletions().first)[id], {day(13)});

        await repo.setActive(id, active: true);
        final entries = await repo.watchEntriesForDay(day(13)).first;
        expect(entries.single.completed, isTrue);
        h = (await repo.watchHabits().first).single;
        expect(h.isActive, isTrue);
      },
    );

    test('archive and restore keep every completion', () async {
      final repo = DriftHabitRepository(db);
      final id = await repo.addHabit(name: 'Run', startDate: day(1));
      await repo.setCompleted(id, day(13), completed: true);
      await repo.setCompleted(id, day(14), completed: true);

      await repo.archiveHabit(id);
      expect(await repo.watchEntriesForDay(day(14)).first, isEmpty);
      var h = (await repo.watchHabits().first).single;
      expect(h.isArchived, isTrue);
      expect(h.isListed, isFalse);
      expect((await repo.watchCompletions().first)[id], {day(13), day(14)});

      await repo.unarchiveHabit(id);
      h = (await repo.watchHabits().first).single;
      expect(h.isArchived, isFalse);
      expect(
        (await repo.watchEntriesForDay(day(14)).first).single.completed,
        isTrue,
      );
    });

    test('completion is idempotent and can be undone for any date', () async {
      final repo = DriftHabitRepository(db);
      final id = await repo.addHabit(name: 'Run', startDate: day(1));
      await repo.setCompleted(id, day(10), completed: true);
      await repo.setCompleted(id, day(10), completed: true);
      expect((await repo.watchCompletions().first)[id], {day(10)});
      await repo.setCompleted(id, day(10), completed: false);
      expect((await repo.watchCompletions().first)[id], isNull);
    });
  });

  group('priorities', () {
    test('store description, level and due date', () async {
      final repo = DriftPriorityRepository(db);
      await repo.addPriority(
        title: ' Plan ',
        category: PriorityCategory.work,
        day: day(15),
        description: ' Q1 ',
        level: PriorityLevel.high,
        dueDate: day(17),
      );
      final p = (await repo.watchForDay(day(15)).first).single;
      expect(p.title, 'Plan');
      expect(p.description, 'Q1');
      expect(p.level, PriorityLevel.high);
      expect(p.date, day(15));
      expect(p.dueDate, day(17));
    });

    test('editing the planned day moves it and keeps completion', () async {
      final repo = DriftPriorityRepository(db);
      final id = await repo.addPriority(
        title: 'A',
        category: PriorityCategory.other,
        day: day(14),
      );
      await repo.setCompleted(id, completed: true);
      await repo.updatePriority(
        id,
        title: 'A',
        category: PriorityCategory.other,
        day: day(16),
      );
      expect(await repo.watchForDay(day(14)).first, isEmpty);
      final moved = (await repo.watchForDay(day(16)).first).single;
      expect(moved.isCompleted, isTrue);
    });

    test('an unfinished priority does not roll over by itself', () async {
      final repo = DriftPriorityRepository(db);
      await repo.addPriority(
        title: 'A',
        category: PriorityCategory.other,
        day: day(14),
      );
      expect(await repo.watchForDay(day(15)).first, isEmpty);
      expect((await repo.watchForDay(day(14)).first).single.date, day(14));
    });

    test('clears the due date and description when edited to none', () async {
      final repo = DriftPriorityRepository(db);
      final id = await repo.addPriority(
        title: 'A',
        category: PriorityCategory.other,
        day: day(14),
        description: 'x',
        dueDate: day(20),
      );
      await repo.updatePriority(
        id,
        title: 'A',
        category: PriorityCategory.other,
        day: day(14),
      );
      final p = (await repo.watchAll().first).single;
      expect(p.description, isNull);
      expect(p.dueDate, isNull);
    });

    test('rejects a due date before the planned day', () async {
      final repo = DriftPriorityRepository(db);
      expect(
        () => repo.addPriority(
          title: 'A',
          category: PriorityCategory.other,
          day: day(15),
          dueDate: day(14),
        ),
        throwsArgumentError,
      );
    });

    test('watchAll returns every day, newest planned day first', () async {
      final repo = DriftPriorityRepository(db);
      for (final d in [14, 16, 15]) {
        await repo.addPriority(
          title: 'P$d',
          category: PriorityCategory.other,
          day: day(d),
        );
      }
      expect((await repo.watchAll().first).map((p) => p.title), [
        'P16',
        'P15',
        'P14',
      ]);
    });

    test('delete removes the priority', () async {
      final repo = DriftPriorityRepository(db);
      final id = await repo.addPriority(
        title: 'A',
        category: PriorityCategory.other,
        day: day(14),
      );
      await repo.deletePriority(id);
      expect(await repo.watchAll().first, isEmpty);
    });
  });

  group('routines', () {
    late DriftRoutineRepository repo;
    setUp(() => repo = DriftRoutineRepository(db));

    Future<List<String>> titles(int routineId, DateTime d) async {
      final days = await repo.watchForDay(d).first;
      return days
          .firstWhere((r) => r.routine.id == routineId)
          .steps
          .map((s) => s.step.title)
          .toList();
    }

    test('routines list morning, evening, then custom', () async {
      await repo.addRoutine(name: 'Wind down', kind: RoutineKind.custom);
      await repo.addRoutine(name: 'Evening', kind: RoutineKind.evening);
      await repo.addRoutine(name: 'Morning', kind: RoutineKind.morning);
      final days = await repo.watchForDay(day(15)).first;
      expect(days.map((d) => d.routine.name), [
        'Morning',
        'Evening',
        'Wind down',
      ]);
    });

    test('steps keep their order and appending goes last', () async {
      final r = await repo.addRoutine(name: 'M', kind: RoutineKind.morning);
      await repo.addStep(r, 'Water');
      await repo.addStep(r, 'Stretch');
      await repo.addStep(r, 'Plan');
      expect(await titles(r, day(15)), ['Water', 'Stretch', 'Plan']);
    });

    test('reordering persists', () async {
      final r = await repo.addRoutine(name: 'M', kind: RoutineKind.morning);
      final a = await repo.addStep(r, 'A');
      final b = await repo.addStep(r, 'B');
      final c = await repo.addStep(r, 'C');
      await repo.reorderSteps(r, [c, a, b]);
      expect(await titles(r, day(15)), ['C', 'A', 'B']);

      // A new step still goes to the end.
      await repo.addStep(r, 'D');
      expect(await titles(r, day(15)), ['C', 'A', 'B', 'D']);
    });

    test('reordering must list exactly the active steps', () async {
      final r = await repo.addRoutine(name: 'M', kind: RoutineKind.morning);
      final a = await repo.addStep(r, 'A');
      final b = await repo.addStep(r, 'B');
      await expectLater(repo.reorderSteps(r, [a]), throwsArgumentError);
      await expectLater(repo.reorderSteps(r, [a, b, 999]), throwsArgumentError);
      await expectLater(repo.reorderSteps(r, [a, a]), throwsArgumentError);
      expect(await titles(r, day(15)), ['A', 'B']);
    });

    test('steps reset each day because completion is per date', () async {
      final r = await repo.addRoutine(name: 'M', kind: RoutineKind.morning);
      final a = await repo.addStep(r, 'A');
      final b = await repo.addStep(r, 'B');
      await repo.setStepCompleted(a, day(15), completed: true);
      await repo.setStepCompleted(a, day(15), completed: true); // idempotent
      await repo.setStepCompleted(b, day(15), completed: true);

      var today = (await repo.watchForDay(day(15)).first).single;
      expect(today.isComplete, isTrue);

      final tomorrow = (await repo.watchForDay(day(16)).first).single;
      expect(tomorrow.completedCount, 0);
      expect(tomorrow.total, 2);

      // The first day is still recorded.
      today = (await repo.watchForDay(day(15)).first).single;
      expect(today.completedCount, 2);
    });

    test('completion can be undone', () async {
      final r = await repo.addRoutine(name: 'M', kind: RoutineKind.morning);
      final a = await repo.addStep(r, 'A');
      await repo.setStepCompleted(a, day(15), completed: true);
      await repo.setStepCompleted(a, day(15), completed: false);
      expect((await repo.watchForDay(day(15)).first).single.completedCount, 0);
    });

    test('removing a step keeps its completion history', () async {
      final r = await repo.addRoutine(name: 'M', kind: RoutineKind.morning);
      final a = await repo.addStep(r, 'A');
      final b = await repo.addStep(r, 'B');
      await repo.setStepCompleted(a, day(14), completed: true);
      await repo.archiveStep(a);

      expect(await titles(r, day(15)), ['B']);
      final history = await repo.watchCompletions().first;
      expect(history.map((c) => c.stepId), [a]);
      expect(history.single.routineId, r);
      expect(history.single.date, day(14));

      // Order of the remaining steps can still be saved.
      await repo.reorderSteps(r, [b]);
    });

    test('removing a routine hides it and keeps its history', () async {
      final r = await repo.addRoutine(name: 'M', kind: RoutineKind.morning);
      final a = await repo.addStep(r, 'A');
      await repo.setStepCompleted(a, day(14), completed: true);
      await repo.archiveRoutine(r);
      expect(await repo.watchForDay(day(15)).first, isEmpty);
      expect(await repo.watchCompletions().first, hasLength(1));
    });

    test('rename and retype a routine, and rename a step', () async {
      final r = await repo.addRoutine(name: 'M', kind: RoutineKind.morning);
      final a = await repo.addStep(r, 'A');
      await repo.updateRoutine(r, name: ' Night ', kind: RoutineKind.evening);
      await repo.updateStep(a, ' Brush ');
      final d = (await repo.watchForDay(day(15)).first).single;
      expect(d.routine.name, 'Night');
      expect(d.routine.kind, RoutineKind.evening);
      expect(d.steps.single.step.title, 'Brush');
    });

    test('a routine with no steps is listed and never complete', () async {
      await repo.addRoutine(name: 'Empty', kind: RoutineKind.custom);
      final d = (await repo.watchForDay(day(15)).first).single;
      expect(d.total, 0);
      expect(d.isComplete, isFalse);
    });
  });

  group('personal goals', () {
    late DriftPersonalGoalRepository repo;
    setUp(() => repo = DriftPersonalGoalRepository(db));

    test('stores target date and manual progress', () async {
      await repo.addGoal(
        title: ' Learn Spanish ',
        description: ' B1 ',
        targetDate: DateTime(2026, 6, 1),
        manualProgress: 25,
      );
      final g = (await repo.watchGoals().first).single;
      expect(g.title, 'Learn Spanish');
      expect(g.description, 'B1');
      expect(g.targetDate, DateTime(2026, 6, 1));
      expect(g.manualProgress, 25);
      expect(g.milestones, isEmpty);
    });

    test('rejects progress outside 0 to 100', () async {
      expect(
        () => repo.addGoal(title: 'G', manualProgress: 101),
        throwsArgumentError,
      );
      final id = await repo.addGoal(title: 'G');
      expect(() => repo.setManualProgress(id, -1), throwsArgumentError);
      expect(() => repo.setManualProgress(id, 101), throwsArgumentError);
      expect((await repo.watchGoals().first).single.manualProgress, 0);
    });

    test('manual progress is saved', () async {
      final id = await repo.addGoal(title: 'G');
      await repo.setManualProgress(id, 40);
      expect((await repo.watchGoals().first).single.manualProgress, 40);
    });

    test('milestones keep order and drive progress', () async {
      final id = await repo.addGoal(title: 'G', manualProgress: 90);
      final m1 = await repo.addMilestone(id, 'One');
      await repo.addMilestone(id, 'Two');
      await repo.addMilestone(id, 'Three');
      await repo.addMilestone(id, 'Four');
      await repo.setMilestoneCompleted(m1, completed: true);

      final g = (await repo.watchGoals().first).single;
      expect(g.milestones.map((m) => m.title), ['One', 'Two', 'Three', 'Four']);
      expect(g.usesMilestones, isTrue);
      expect(
        (await repo.watchGoals().first).single.milestones.first.isCompleted,
        isTrue,
      );
    });

    test('milestones can be renamed, cleared and deleted', () async {
      final id = await repo.addGoal(title: 'G');
      final m = await repo.addMilestone(id, 'One');
      await repo.setMilestoneCompleted(m, completed: true);
      await repo.setMilestoneCompleted(m, completed: false);
      await repo.updateMilestone(m, ' Uno ');
      var g = (await repo.watchGoals().first).single;
      expect(g.milestones.single.title, 'Uno');
      expect(g.milestones.single.isCompleted, isFalse);

      await repo.deleteMilestone(m);
      g = (await repo.watchGoals().first).single;
      expect(g.milestones, isEmpty);
    });

    test('update clears an unset target date and description', () async {
      final id = await repo.addGoal(
        title: 'G',
        description: 'x',
        targetDate: day(20),
      );
      await repo.updateGoal(id, title: 'H');
      final g = (await repo.watchGoals().first).single;
      expect(g.title, 'H');
      expect(g.description, isNull);
      expect(g.targetDate, isNull);
    });

    test('archived goals leave the list but milestones stay stored', () async {
      final id = await repo.addGoal(title: 'G');
      await repo.addMilestone(id, 'One');
      await repo.archiveGoal(id);
      expect(await repo.watchGoals().first, isEmpty);
      expect(await db.select(db.goalMilestones).get(), hasLength(1));
    });
  });
}
