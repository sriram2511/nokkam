import 'package:drift/drift.dart';

import '../../core/utils/date_utils.dart';
import '../../domain/models/habit.dart';
import '../../domain/models/personal_goal.dart';
import '../../domain/models/priority.dart';
import '../../domain/models/routine.dart';
import '../../domain/repositories/repositories.dart';
import '../../domain/services/discipline_rules.dart';
import '../../domain/services/habit_stats.dart';
import '../database/app_database.dart';

String? _blankToNull(String? s) {
  final t = s?.trim();
  return (t == null || t.isEmpty) ? null : t;
}

// -- Habits -----------------------------------------------------------------

class DriftHabitRepository implements HabitRepository {
  DriftHabitRepository(this._db);
  final AppDatabase _db;

  Habit _toHabit(HabitRow r) => Habit(
    id: r.id,
    name: r.name,
    description: r.description,
    category: HabitCategory.fromName(r.category),
    weekdayMask: r.weekdayMask,
    startDate: parseDayKey(r.startDate),
    isActive: r.isActive,
    isArchived: r.archivedAt != null,
  );

  @override
  Stream<List<HabitEntry>> watchEntriesForDay(DateTime day) {
    final key = dayKey(day);
    final habits = _db.habits;
    final completions = _db.habitCompletions;

    final query =
        _db.select(habits).join([
            leftOuterJoin(
              completions,
              completions.habitId.equalsExp(habits.id) &
                  completions.date.equals(key),
            ),
          ])
          ..where(habits.archivedAt.isNull() & habits.isActive.equals(true))
          ..orderBy([OrderingTerm.asc(habits.id)]);

    return query.watch().map(
      (rows) => [
        for (final row in rows)
          if (isScheduled(_toHabit(row.readTable(habits)), day))
            HabitEntry(
              habit: _toHabit(row.readTable(habits)),
              completed: row.readTableOrNull(completions) != null,
            ),
      ],
    );
  }

  @override
  Stream<List<Habit>> watchHabits() {
    final query = _db.select(_db.habits)
      ..orderBy([(h) => OrderingTerm.asc(h.id)]);
    return query.watch().map((rows) => rows.map(_toHabit).toList());
  }

  @override
  Stream<Map<int, Set<DateTime>>> watchCompletions() {
    return _db.select(_db.habitCompletions).watch().map((rows) {
      final out = <int, Set<DateTime>>{};
      for (final r in rows) {
        final d = parseDayKey(r.date);
        if (d != null) out.putIfAbsent(r.habitId, () => {}).add(d);
      }
      return out;
    });
  }

  @override
  Future<int> addHabit({
    required String name,
    String? description,
    HabitCategory category = HabitCategory.other,
    int weekdayMask = allWeekdays,
    DateTime? startDate,
  }) {
    _checkMask(weekdayMask);
    return _db
        .into(_db.habits)
        .insert(
          HabitsCompanion.insert(
            name: name.trim(),
            description: Value(_blankToNull(description)),
            category: Value(category.name),
            weekdayMask: Value(weekdayMask),
            startDate: Value(dayKey(startDate ?? DateTime.now())),
          ),
        );
  }

  @override
  Future<void> updateHabit(
    int id, {
    required String name,
    String? description,
    HabitCategory? category,
    int? weekdayMask,
    DateTime? startDate,
  }) async {
    if (weekdayMask != null) _checkMask(weekdayMask);
    await (_db.update(_db.habits)..where((h) => h.id.equals(id))).write(
      HabitsCompanion(
        name: Value(name.trim()),
        description: Value(_blankToNull(description)),
        category: Value.absentIfNull(category?.name),
        weekdayMask: Value.absentIfNull(weekdayMask),
        startDate: Value.absentIfNull(
          startDate == null ? null : dayKey(startDate),
        ),
      ),
    );
  }

  void _checkMask(int mask) {
    if (!isValidWeekdayMask(mask)) {
      throw ArgumentError.value(mask, 'weekdayMask', 'Select 1 to 7 weekdays');
    }
  }

  @override
  Future<void> setActive(int id, {required bool active}) async {
    await (_db.update(_db.habits)..where((h) => h.id.equals(id))).write(
      HabitsCompanion(isActive: Value(active)),
    );
  }

  @override
  Future<void> archiveHabit(int id) async {
    await (_db.update(_db.habits)..where((h) => h.id.equals(id))).write(
      HabitsCompanion(archivedAt: Value(DateTime.now())),
    );
  }

  @override
  Future<void> unarchiveHabit(int id) async {
    await (_db.update(_db.habits)..where((h) => h.id.equals(id))).write(
      const HabitsCompanion(archivedAt: Value(null)),
    );
  }

  @override
  Future<void> setCompleted(
    int habitId,
    DateTime day, {
    required bool completed,
  }) async {
    final key = dayKey(day);
    if (completed) {
      await _db
          .into(_db.habitCompletions)
          .insert(
            HabitCompletionsCompanion.insert(habitId: habitId, date: key),
            mode: InsertMode.insertOrIgnore,
          );
    } else {
      await (_db.delete(
        _db.habitCompletions,
      )..where((c) => c.habitId.equals(habitId) & c.date.equals(key))).go();
    }
  }
}

// -- Priorities -------------------------------------------------------------

class DriftPriorityRepository implements PriorityRepository {
  DriftPriorityRepository(this._db);
  final AppDatabase _db;

  Priority _toPriority(PriorityRow r) => Priority(
    id: r.id,
    title: r.title,
    description: r.description,
    category: PriorityCategory.fromName(r.category),
    level: PriorityLevel.fromName(r.level),
    isCompleted: r.isCompleted,
    date: parseDayKey(r.date) ?? dateOnly(r.createdAt),
    dueDate: parseDayKey(r.dueDate),
  );

  @override
  Stream<List<Priority>> watchForDay(DateTime day) {
    final query = _db.select(_db.priorities)
      ..where((p) => p.date.equals(dayKey(day)))
      ..orderBy([(p) => OrderingTerm.asc(p.id)]);
    return query.watch().map((rows) => rows.map(_toPriority).toList());
  }

  @override
  Stream<List<Priority>> watchAll() {
    final query = _db.select(_db.priorities)
      ..orderBy([
        (p) => OrderingTerm.desc(p.date),
        (p) => OrderingTerm.asc(p.id),
      ]);
    return query.watch().map((rows) => rows.map(_toPriority).toList());
  }

  @override
  Future<int> addPriority({
    required String title,
    required PriorityCategory category,
    required DateTime day,
    String? description,
    PriorityLevel level = PriorityLevel.medium,
    DateTime? dueDate,
  }) {
    _checkDue(day, dueDate);
    return _db
        .into(_db.priorities)
        .insert(
          PrioritiesCompanion.insert(
            title: title.trim(),
            date: dayKey(day),
            category: Value(category.name),
            description: Value(_blankToNull(description)),
            level: Value(level.name),
            dueDate: Value(dueDate == null ? null : dayKey(dueDate)),
          ),
        );
  }

  @override
  Future<void> updatePriority(
    int id, {
    required String title,
    required PriorityCategory category,
    required DateTime day,
    String? description,
    PriorityLevel level = PriorityLevel.medium,
    DateTime? dueDate,
  }) async {
    _checkDue(day, dueDate);
    await (_db.update(_db.priorities)..where((p) => p.id.equals(id))).write(
      PrioritiesCompanion(
        title: Value(title.trim()),
        category: Value(category.name),
        date: Value(dayKey(day)),
        description: Value(_blankToNull(description)),
        level: Value(level.name),
        dueDate: Value(dueDate == null ? null : dayKey(dueDate)),
      ),
    );
  }

  void _checkDue(DateTime day, DateTime? due) {
    final error = validateDueDate(planned: day, due: due);
    if (error != null) throw ArgumentError.value(due, 'dueDate', error);
  }

  @override
  Future<void> setCompleted(int id, {required bool completed}) async {
    await (_db.update(_db.priorities)..where((p) => p.id.equals(id))).write(
      PrioritiesCompanion(
        isCompleted: Value(completed),
        completedAt: Value(completed ? DateTime.now() : null),
      ),
    );
  }

  @override
  Future<void> deletePriority(int id) async {
    await (_db.delete(_db.priorities)..where((p) => p.id.equals(id))).go();
  }
}

// -- Routines ---------------------------------------------------------------

class DriftRoutineRepository implements RoutineRepository {
  DriftRoutineRepository(this._db);
  final AppDatabase _db;

  @override
  Stream<List<RoutineDay>> watchForDay(DateTime day) {
    final routines = _db.routines;
    final steps = _db.routineSteps;
    final done = _db.routineStepCompletions;

    final query =
        _db.select(routines).join([
            leftOuterJoin(
              steps,
              steps.routineId.equalsExp(routines.id) &
                  steps.archivedAt.isNull(),
            ),
            leftOuterJoin(
              done,
              done.stepId.equalsExp(steps.id) & done.date.equals(dayKey(day)),
            ),
          ])
          ..where(routines.archivedAt.isNull())
          ..orderBy([
            OrderingTerm.asc(routines.id),
            OrderingTerm.asc(steps.sortOrder),
            OrderingTerm.asc(steps.id),
          ]);

    return query.watch().map((rows) {
      final byRoutine = <int, (Routine, List<RoutineStepEntry>)>{};
      for (final row in rows) {
        final r = row.readTable(routines);
        final entry = byRoutine.putIfAbsent(
          r.id,
          () => (
            Routine(id: r.id, name: r.name, kind: RoutineKind.fromName(r.kind)),
            <RoutineStepEntry>[],
          ),
        );
        final s = row.readTableOrNull(steps);
        if (s != null) {
          entry.$2.add(
            RoutineStepEntry(
              step: RoutineStep(
                id: s.id,
                routineId: s.routineId,
                title: s.title,
                sortOrder: s.sortOrder,
              ),
              completed: row.readTableOrNull(done) != null,
            ),
          );
        }
      }
      final days = [
        for (final e in byRoutine.values)
          RoutineDay(routine: e.$1, steps: e.$2),
      ];
      // Morning, evening, then custom. Stable, so creation order holds.
      days.sort((a, b) => a.routine.kind.index.compareTo(b.routine.kind.index));
      return days;
    });
  }

  @override
  Stream<List<RoutineStepCompletion>> watchCompletions() {
    final steps = _db.routineSteps;
    final done = _db.routineStepCompletions;
    final query = _db.select(done).join([
      innerJoin(steps, steps.id.equalsExp(done.stepId)),
    ]);
    return query.watch().map(
      (rows) => [
        for (final row in rows)
          if (parseDayKey(row.readTable(done).date) case final d?)
            RoutineStepCompletion(
              stepId: row.readTable(done).stepId,
              routineId: row.readTable(steps).routineId,
              date: d,
            ),
      ],
    );
  }

  @override
  Future<int> addRoutine({required String name, required RoutineKind kind}) {
    return _db
        .into(_db.routines)
        .insert(
          RoutinesCompanion.insert(name: name.trim(), kind: Value(kind.name)),
        );
  }

  @override
  Future<void> updateRoutine(
    int id, {
    required String name,
    required RoutineKind kind,
  }) async {
    await (_db.update(_db.routines)..where((r) => r.id.equals(id))).write(
      RoutinesCompanion(name: Value(name.trim()), kind: Value(kind.name)),
    );
  }

  @override
  Future<void> archiveRoutine(int id) async {
    await (_db.update(_db.routines)..where((r) => r.id.equals(id))).write(
      RoutinesCompanion(archivedAt: Value(DateTime.now())),
    );
  }

  @override
  Future<int> addStep(int routineId, String title) {
    return _db.transaction(() async {
      final maxOrder = _db.routineSteps.sortOrder.max();
      final row =
          await (_db.selectOnly(_db.routineSteps)
                ..addColumns([maxOrder])
                ..where(_db.routineSteps.routineId.equals(routineId)))
              .getSingle();
      final next = (row.read(maxOrder) ?? -1) + 1;
      return _db
          .into(_db.routineSteps)
          .insert(
            RoutineStepsCompanion.insert(
              routineId: routineId,
              title: title.trim(),
              sortOrder: next,
            ),
          );
    });
  }

  @override
  Future<void> updateStep(int stepId, String title) async {
    await (_db.update(_db.routineSteps)..where((s) => s.id.equals(stepId)))
        .write(RoutineStepsCompanion(title: Value(title.trim())));
  }

  @override
  Future<void> archiveStep(int stepId) async {
    await (_db.update(_db.routineSteps)..where((s) => s.id.equals(stepId)))
        .write(RoutineStepsCompanion(archivedAt: Value(DateTime.now())));
  }

  @override
  Future<void> reorderSteps(int routineId, List<int> orderedStepIds) {
    return _db.transaction(() async {
      final active =
          await (_db.select(_db.routineSteps)..where(
                (s) => s.routineId.equals(routineId) & s.archivedAt.isNull(),
              ))
              .get();
      final activeIds = {for (final s in active) s.id};
      final ordered = orderedStepIds.toSet();
      if (orderedStepIds.length != activeIds.length ||
          ordered.length != orderedStepIds.length ||
          !activeIds.containsAll(ordered)) {
        throw ArgumentError.value(
          orderedStepIds,
          'orderedStepIds',
          'Must list exactly the active steps of the routine',
        );
      }
      for (var i = 0; i < orderedStepIds.length; i++) {
        await (_db.update(_db.routineSteps)
              ..where((s) => s.id.equals(orderedStepIds[i])))
            .write(RoutineStepsCompanion(sortOrder: Value(i)));
      }
    });
  }

  @override
  Future<void> setStepCompleted(
    int stepId,
    DateTime day, {
    required bool completed,
  }) async {
    final key = dayKey(day);
    if (completed) {
      await _db
          .into(_db.routineStepCompletions)
          .insert(
            RoutineStepCompletionsCompanion.insert(stepId: stepId, date: key),
            mode: InsertMode.insertOrIgnore,
          );
    } else {
      await (_db.delete(
        _db.routineStepCompletions,
      )..where((c) => c.stepId.equals(stepId) & c.date.equals(key))).go();
    }
  }
}

// -- Personal goals ---------------------------------------------------------

class DriftPersonalGoalRepository implements PersonalGoalRepository {
  DriftPersonalGoalRepository(this._db);
  final AppDatabase _db;

  @override
  Stream<List<PersonalGoal>> watchGoals() {
    final goals = _db.personalGoals;
    final ms = _db.goalMilestones;
    final query =
        _db.select(goals).join([
            leftOuterJoin(ms, ms.goalId.equalsExp(goals.id)),
          ])
          ..where(goals.archivedAt.isNull())
          ..orderBy([
            OrderingTerm.asc(goals.id),
            OrderingTerm.asc(ms.sortOrder),
            OrderingTerm.asc(ms.id),
          ]);

    return query.watch().map((rows) {
      final byGoal = <int, (PersonalGoalRow, List<GoalMilestone>)>{};
      for (final row in rows) {
        final g = row.readTable(goals);
        final entry = byGoal.putIfAbsent(g.id, () => (g, <GoalMilestone>[]));
        final m = row.readTableOrNull(ms);
        if (m != null) {
          entry.$2.add(
            GoalMilestone(
              id: m.id,
              goalId: m.goalId,
              title: m.title,
              isCompleted: m.isCompleted,
              sortOrder: m.sortOrder,
            ),
          );
        }
      }
      return [
        for (final e in byGoal.values)
          PersonalGoal(
            id: e.$1.id,
            title: e.$1.title,
            description: e.$1.description,
            targetDate: parseDayKey(e.$1.targetDate),
            manualProgress: e.$1.manualProgress,
            milestones: e.$2,
            isArchived: false,
          ),
      ];
    });
  }

  void _checkProgress(int percent) {
    final error = validateGoalProgress(percent);
    if (error != null) throw ArgumentError.value(percent, 'progress', error);
  }

  @override
  Future<int> addGoal({
    required String title,
    String? description,
    DateTime? targetDate,
    int manualProgress = 0,
  }) {
    _checkProgress(manualProgress);
    return _db
        .into(_db.personalGoals)
        .insert(
          PersonalGoalsCompanion.insert(
            title: title.trim(),
            description: Value(_blankToNull(description)),
            targetDate: Value(targetDate == null ? null : dayKey(targetDate)),
            manualProgress: Value(manualProgress),
          ),
        );
  }

  @override
  Future<void> updateGoal(
    int id, {
    required String title,
    String? description,
    DateTime? targetDate,
  }) async {
    await (_db.update(_db.personalGoals)..where((g) => g.id.equals(id))).write(
      PersonalGoalsCompanion(
        title: Value(title.trim()),
        description: Value(_blankToNull(description)),
        targetDate: Value(targetDate == null ? null : dayKey(targetDate)),
      ),
    );
  }

  @override
  Future<void> setManualProgress(int id, int percent) async {
    _checkProgress(percent);
    await (_db.update(_db.personalGoals)..where((g) => g.id.equals(id))).write(
      PersonalGoalsCompanion(manualProgress: Value(percent)),
    );
  }

  @override
  Future<void> archiveGoal(int id) async {
    await (_db.update(_db.personalGoals)..where((g) => g.id.equals(id))).write(
      PersonalGoalsCompanion(archivedAt: Value(DateTime.now())),
    );
  }

  @override
  Future<int> addMilestone(int goalId, String title) {
    return _db.transaction(() async {
      final maxOrder = _db.goalMilestones.sortOrder.max();
      final row =
          await (_db.selectOnly(_db.goalMilestones)
                ..addColumns([maxOrder])
                ..where(_db.goalMilestones.goalId.equals(goalId)))
              .getSingle();
      return _db
          .into(_db.goalMilestones)
          .insert(
            GoalMilestonesCompanion.insert(
              goalId: goalId,
              title: title.trim(),
              sortOrder: (row.read(maxOrder) ?? -1) + 1,
            ),
          );
    });
  }

  @override
  Future<void> updateMilestone(int id, String title) async {
    await (_db.update(_db.goalMilestones)..where((m) => m.id.equals(id))).write(
      GoalMilestonesCompanion(title: Value(title.trim())),
    );
  }

  @override
  Future<void> setMilestoneCompleted(int id, {required bool completed}) async {
    await (_db.update(_db.goalMilestones)..where((m) => m.id.equals(id))).write(
      GoalMilestonesCompanion(
        isCompleted: Value(completed),
        completedAt: Value(completed ? DateTime.now() : null),
      ),
    );
  }

  @override
  Future<void> deleteMilestone(int id) async {
    await (_db.delete(_db.goalMilestones)..where((m) => m.id.equals(id))).go();
  }
}
