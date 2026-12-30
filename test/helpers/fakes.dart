import 'dart:async';

import 'package:nokkam/core/utils/date_utils.dart';

import 'package:nokkam/data/books/google_books_api.dart';
import 'package:nokkam/domain/models/app_theme_mode.dart';
import 'package:nokkam/domain/models/book.dart';
import 'package:nokkam/domain/services/reading_rules.dart';
import 'package:nokkam/domain/models/food.dart';
import 'package:nokkam/domain/models/habit.dart';
import 'package:nokkam/domain/models/health_metric.dart';
import 'package:nokkam/domain/models/insights.dart';
import 'package:nokkam/domain/models/insights_range.dart';
import 'package:nokkam/domain/models/meal.dart';
import 'package:nokkam/domain/models/nutrition.dart';
import 'package:nokkam/domain/models/personal_goal.dart';
import 'package:nokkam/domain/models/priority.dart';
import 'package:nokkam/domain/models/routine.dart';
import 'package:nokkam/domain/models/screen_time.dart';
import 'package:nokkam/domain/models/sleep.dart';
import 'package:nokkam/domain/models/usage_history.dart';
import 'package:nokkam/domain/models/user_preferences.dart';
import 'package:nokkam/domain/models/workout.dart';
import 'package:nokkam/domain/repositories/repositories.dart';
import 'package:nokkam/domain/services/habit_stats.dart';

/// A value that can be watched. Emits the current value first, then changes.
/// Built on a broadcast controller so tests leave no pending timers.
class Live<T> {
  Live(this._value);

  T _value;
  final _controller = StreamController<T>.broadcast();

  T get value => _value;
  set value(T v) {
    _value = v;
    _controller.add(v);
  }

  Stream<T> watch() async* {
    yield _value;
    yield* _controller.stream;
  }
}

class FakeHabitRepository implements HabitRepository {
  /// [done] marks habits completed on the first day that is watched, which
  /// suits single-day tests.
  FakeHabitRepository({List<Habit> habits = const [], Set<int> done = const {}})
    : _habits = List.of(habits),
      _pendingDone = Set.of(done);

  final List<Habit> _habits;
  final Set<int> _pendingDone;
  final Map<int, Set<DateTime>> _completions = {};
  final _tick = Live<int>(0);
  int _nextId = 100;

  List<Habit> get habits => List.unmodifiable(_habits);
  Map<int, Set<DateTime>> get completions => _completions;

  void _emit() => _tick.value = _tick.value + 1;

  List<HabitEntry> _entries(DateTime day) {
    final d = dateOnly(day);
    for (final id in _pendingDone) {
      _completions.putIfAbsent(id, () => {}).add(d);
    }
    _pendingDone.clear();
    return [
      for (final h in _habits)
        if (h.isListed && isScheduled(h, d))
          HabitEntry(
            habit: h,
            completed: _completions[h.id]?.contains(d) ?? false,
          ),
    ];
  }

  @override
  Stream<List<HabitEntry>> watchEntriesForDay(DateTime day) =>
      _tick.watch().map((_) => _entries(day));

  @override
  Stream<List<Habit>> watchHabits() => _tick.watch().map((_) => habits);

  @override
  Stream<Map<int, Set<DateTime>>> watchCompletions() => _tick.watch().map(
    (_) => {for (final e in _completions.entries) e.key: Set.of(e.value)},
  );

  void _replace(int id, Habit Function(Habit) change) {
    final i = _habits.indexWhere((h) => h.id == id);
    if (i >= 0) _habits[i] = change(_habits[i]);
    _emit();
  }

  @override
  Future<int> addHabit({
    required String name,
    String? description,
    HabitCategory category = HabitCategory.other,
    int weekdayMask = allWeekdays,
    DateTime? startDate,
  }) async {
    final id = _nextId++;
    _habits.add(
      Habit(
        id: id,
        name: name.trim(),
        description: description,
        category: category,
        weekdayMask: weekdayMask,
        startDate: startDate == null ? null : dateOnly(startDate),
      ),
    );
    _emit();
    return id;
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
    _replace(
      id,
      (h) => Habit(
        id: id,
        name: name.trim(),
        description: description,
        category: category ?? h.category,
        weekdayMask: weekdayMask ?? h.weekdayMask,
        startDate: startDate ?? h.startDate,
        isActive: h.isActive,
        isArchived: h.isArchived,
      ),
    );
  }

  Habit _with(Habit h, {bool? active, bool? archived}) => Habit(
    id: h.id,
    name: h.name,
    description: h.description,
    category: h.category,
    weekdayMask: h.weekdayMask,
    startDate: h.startDate,
    isActive: active ?? h.isActive,
    isArchived: archived ?? h.isArchived,
  );

  @override
  Future<void> setActive(int id, {required bool active}) async =>
      _replace(id, (h) => _with(h, active: active));

  @override
  Future<void> archiveHabit(int id) async =>
      _replace(id, (h) => _with(h, archived: true));

  @override
  Future<void> unarchiveHabit(int id) async =>
      _replace(id, (h) => _with(h, archived: false));

  @override
  Future<void> setCompleted(
    int habitId,
    DateTime day, {
    required bool completed,
  }) async {
    final set = _completions.putIfAbsent(habitId, () => {});
    completed ? set.add(dateOnly(day)) : set.remove(dateOnly(day));
    _emit();
  }
}

class FakePriorityRepository implements PriorityRepository {
  FakePriorityRepository({List<Priority> priorities = const []})
    : _items = Live(List.of(priorities));

  final Live<List<Priority>> _items;
  int _nextId = 100;

  List<Priority> get items => _items.value;

  @override
  Stream<List<Priority>> watchForDay(DateTime day) => _items.watch();

  @override
  Stream<List<Priority>> watchAll() => _items.watch();

  Priority _build(
    int id, {
    required String title,
    required PriorityCategory category,
    required DateTime day,
    required bool done,
    String? description,
    PriorityLevel level = PriorityLevel.medium,
    DateTime? dueDate,
  }) => Priority(
    id: id,
    title: title.trim(),
    description: description,
    category: category,
    level: level,
    isCompleted: done,
    date: dateOnly(day),
    dueDate: dueDate,
  );

  @override
  Future<int> addPriority({
    required String title,
    required PriorityCategory category,
    required DateTime day,
    String? description,
    PriorityLevel level = PriorityLevel.medium,
    DateTime? dueDate,
  }) async {
    final id = _nextId++;
    _items.value = [
      ..._items.value,
      _build(
        id,
        title: title,
        category: category,
        day: day,
        done: false,
        description: description,
        level: level,
        dueDate: dueDate,
      ),
    ];
    return id;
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
    _items.value = [
      for (final p in _items.value)
        if (p.id == id)
          _build(
            id,
            title: title,
            category: category,
            day: day,
            done: p.isCompleted,
            description: description,
            level: level,
            dueDate: dueDate,
          )
        else
          p,
    ];
  }

  @override
  Future<void> setCompleted(int id, {required bool completed}) async {
    _items.value = [
      for (final p in _items.value)
        if (p.id == id)
          _build(
            id,
            title: p.title,
            category: p.category,
            day: p.date,
            done: completed,
            description: p.description,
            level: p.level,
            dueDate: p.dueDate,
          )
        else
          p,
    ];
  }

  @override
  Future<void> deletePriority(int id) async {
    _items.value = _items.value.where((p) => p.id != id).toList();
  }
}

class FakeRoutineRepository implements RoutineRepository {
  FakeRoutineRepository({List<Routine> routines = const []})
    : _routines = List.of(routines);

  final List<Routine> _routines;
  final List<RoutineStep> _steps = [];
  final Set<int> _archivedSteps = {};
  final Set<int> _archivedRoutines = {};
  final List<RoutineStepCompletion> _done = [];
  final _tick = Live<int>(0);
  int _nextId = 100;

  void _emit() => _tick.value = _tick.value + 1;

  List<RoutineStep> _active(int routineId) =>
      _steps
          .where(
            (s) => s.routineId == routineId && !_archivedSteps.contains(s.id),
          )
          .toList()
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

  @override
  Stream<List<RoutineDay>> watchForDay(DateTime day) => _tick.watch().map((_) {
    final d = dateOnly(day);
    final days = [
      for (final r in _routines)
        if (!_archivedRoutines.contains(r.id))
          RoutineDay(
            routine: r,
            steps: [
              for (final s in _active(r.id))
                RoutineStepEntry(
                  step: s,
                  completed: _done.any((c) => c.stepId == s.id && c.date == d),
                ),
            ],
          ),
    ];
    days.sort((a, b) => a.routine.kind.index.compareTo(b.routine.kind.index));
    return days;
  });

  @override
  Stream<List<RoutineStepCompletion>> watchCompletions() =>
      _tick.watch().map((_) => List.of(_done));

  @override
  Future<int> addRoutine({
    required String name,
    required RoutineKind kind,
  }) async {
    final id = _nextId++;
    _routines.add(Routine(id: id, name: name.trim(), kind: kind));
    _emit();
    return id;
  }

  @override
  Future<void> updateRoutine(
    int id, {
    required String name,
    required RoutineKind kind,
  }) async {
    final i = _routines.indexWhere((r) => r.id == id);
    _routines[i] = Routine(id: id, name: name.trim(), kind: kind);
    _emit();
  }

  @override
  Future<void> archiveRoutine(int id) async {
    _archivedRoutines.add(id);
    _emit();
  }

  @override
  Future<int> addStep(int routineId, String title) async {
    final id = _nextId++;
    final order = _steps
        .where((s) => s.routineId == routineId)
        .fold<int>(-1, (m, s) => s.sortOrder > m ? s.sortOrder : m);
    _steps.add(
      RoutineStep(
        id: id,
        routineId: routineId,
        title: title.trim(),
        sortOrder: order + 1,
      ),
    );
    _emit();
    return id;
  }

  @override
  Future<void> updateStep(int stepId, String title) async {
    final i = _steps.indexWhere((s) => s.id == stepId);
    final s = _steps[i];
    _steps[i] = RoutineStep(
      id: s.id,
      routineId: s.routineId,
      title: title.trim(),
      sortOrder: s.sortOrder,
    );
    _emit();
  }

  @override
  Future<void> archiveStep(int stepId) async {
    _archivedSteps.add(stepId);
    _emit();
  }

  @override
  Future<void> reorderSteps(int routineId, List<int> orderedStepIds) async {
    for (var i = 0; i < orderedStepIds.length; i++) {
      final idx = _steps.indexWhere((s) => s.id == orderedStepIds[i]);
      final s = _steps[idx];
      _steps[idx] = RoutineStep(
        id: s.id,
        routineId: s.routineId,
        title: s.title,
        sortOrder: i,
      );
    }
    _emit();
  }

  @override
  Future<void> setStepCompleted(
    int stepId,
    DateTime day, {
    required bool completed,
  }) async {
    final d = dateOnly(day);
    _done.removeWhere((c) => c.stepId == stepId && c.date == d);
    if (completed) {
      final routineId = _steps.firstWhere((s) => s.id == stepId).routineId;
      _done.add(
        RoutineStepCompletion(stepId: stepId, routineId: routineId, date: d),
      );
    }
    _emit();
  }
}

class FakePersonalGoalRepository implements PersonalGoalRepository {
  FakePersonalGoalRepository({List<PersonalGoal> goals = const []})
    : _goals = Live(List.of(goals));

  final Live<List<PersonalGoal>> _goals;
  int _nextId = 100;

  List<PersonalGoal> get goals => _goals.value;

  @override
  Stream<List<PersonalGoal>> watchGoals() => _goals.watch();

  PersonalGoal _copy(
    PersonalGoal g, {
    String? title,
    String? description,
    DateTime? targetDate,
    bool setDetails = false,
    int? progress,
    List<GoalMilestone>? milestones,
  }) => PersonalGoal(
    id: g.id,
    title: title ?? g.title,
    description: setDetails ? description : g.description,
    targetDate: setDetails ? targetDate : g.targetDate,
    manualProgress: progress ?? g.manualProgress,
    milestones: milestones ?? g.milestones,
  );

  void _change(int id, PersonalGoal Function(PersonalGoal) f) {
    _goals.value = [
      for (final g in _goals.value)
        if (g.id == id) f(g) else g,
    ];
  }

  @override
  Future<int> addGoal({
    required String title,
    String? description,
    DateTime? targetDate,
    int manualProgress = 0,
  }) async {
    final id = _nextId++;
    _goals.value = [
      ..._goals.value,
      PersonalGoal(
        id: id,
        title: title.trim(),
        description: description,
        targetDate: targetDate,
        manualProgress: manualProgress,
      ),
    ];
    return id;
  }

  @override
  Future<void> updateGoal(
    int id, {
    required String title,
    String? description,
    DateTime? targetDate,
  }) async => _change(
    id,
    (g) => _copy(
      g,
      title: title.trim(),
      description: description,
      targetDate: targetDate,
      setDetails: true,
    ),
  );

  @override
  Future<void> setManualProgress(int id, int percent) async {
    if (percent < 0 || percent > 100) throw ArgumentError.value(percent);
    _change(id, (g) => _copy(g, progress: percent));
  }

  @override
  Future<void> archiveGoal(int id) async {
    _goals.value = _goals.value.where((g) => g.id != id).toList();
  }

  @override
  Future<int> addMilestone(int goalId, String title) async {
    final id = _nextId++;
    _change(
      goalId,
      (g) => _copy(
        g,
        milestones: [
          ...g.milestones,
          GoalMilestone(
            id: id,
            goalId: goalId,
            title: title.trim(),
            isCompleted: false,
            sortOrder: g.milestones.length,
          ),
        ],
      ),
    );
    return id;
  }

  void _changeMilestone(int id, GoalMilestone Function(GoalMilestone) f) {
    _goals.value = [
      for (final g in _goals.value)
        _copy(
          g,
          milestones: [for (final m in g.milestones) m.id == id ? f(m) : m],
        ),
    ];
  }

  @override
  Future<void> updateMilestone(int id, String title) async => _changeMilestone(
    id,
    (m) => GoalMilestone(
      id: m.id,
      goalId: m.goalId,
      title: title.trim(),
      isCompleted: m.isCompleted,
      sortOrder: m.sortOrder,
    ),
  );

  @override
  Future<void> setMilestoneCompleted(int id, {required bool completed}) async =>
      _changeMilestone(
        id,
        (m) => GoalMilestone(
          id: m.id,
          goalId: m.goalId,
          title: m.title,
          isCompleted: completed,
          sortOrder: m.sortOrder,
        ),
      );

  @override
  Future<void> deleteMilestone(int id) async {
    _goals.value = [
      for (final g in _goals.value)
        _copy(g, milestones: g.milestones.where((m) => m.id != id).toList()),
    ];
  }
}

class FakeHealthRepository implements HealthRepository {
  FakeHealthRepository({List<HealthMetric> metrics = const []})
    : _metrics = Live(List.of(metrics));

  final Live<List<HealthMetric>> _metrics;
  int _nextId = 100;

  List<HealthMetric> get metrics => _metrics.value;

  List<HealthMetric> _sorted(HealthMetricType type) =>
      _metrics.value.where((m) => m.type == type).toList()
        ..sort((a, b) => b.measuredAt.compareTo(a.measuredAt));

  @override
  Stream<HealthMetric?> watchLatest(HealthMetricType type) =>
      _metrics.watch().map((_) => _sorted(type).firstOrNull);

  @override
  Stream<List<HealthMetric>> watchRecent(
    HealthMetricType type, {
    int limit = 5,
  }) => _metrics.watch().map((_) => _sorted(type).take(limit).toList());

  @override
  Future<int> addMetric({
    required HealthMetricType type,
    required double value,
    required String unit,
    required DateTime measuredAt,
    MetricSource source = MetricSource.manual,
    String? externalId,
  }) async {
    final id = _nextId++;
    _metrics.value = [
      ..._metrics.value,
      HealthMetric(
        id: id,
        type: type,
        value: value,
        unit: unit,
        measuredAt: measuredAt,
        source: source,
        externalId: externalId,
      ),
    ];
    return id;
  }

  @override
  Stream<List<HealthMetric>> watchRange(
    HealthMetricType type, {
    required DateTime from,
    required DateTime to,
  }) => _metrics.watch().map((_) {
    final start = dateOnly(from);
    final end = DateTime(to.year, to.month, to.day + 1);
    return _sorted(type)
        .where(
          (m) => !m.measuredAt.isBefore(start) && m.measuredAt.isBefore(end),
        )
        .toList();
  });

  @override
  Stream<List<SleepSession>> watchSleepSessions({
    required DateTime from,
    required DateTime to,
  }) => Stream.value(const []);

  @override
  Future<int> upsertDailyTotal({
    required HealthMetricType type,
    required DateTime day,
    required double value,
    required String unit,
  }) async {
    final existing = _metrics.value
        .where(
          (m) =>
              m.type == type &&
              m.isManual &&
              dateOnly(m.measuredAt) == dateOnly(day),
        )
        .firstOrNull;
    if (existing != null) {
      await updateMetric(
        existing.id,
        value: value,
        unit: unit,
        measuredAt: existing.measuredAt,
      );
      return existing.id;
    }
    return addMetric(
      type: type,
      value: value,
      unit: unit,
      measuredAt: DateTime(day.year, day.month, day.day, 12),
    );
  }

  @override
  Future<void> updateMetric(
    int id, {
    required double value,
    required String unit,
    required DateTime measuredAt,
  }) async {
    _metrics.value = [
      for (final m in _metrics.value)
        if (m.id == id)
          HealthMetric(
            id: id,
            type: m.type,
            value: value,
            unit: unit,
            measuredAt: measuredAt,
            source: m.source,
            externalId: m.externalId,
          )
        else
          m,
    ];
  }

  @override
  Future<void> deleteMetric(int id) async {
    _metrics.value = _metrics.value.where((m) => m.id != id).toList();
  }
}

class FakeWorkoutRepository implements WorkoutRepository {
  FakeWorkoutRepository({List<Workout> workouts = const []})
    : _items = Live(List.of(workouts));

  final Live<List<Workout>> _items;
  int _nextId = 100;

  List<Workout> get items => _items.value;

  @override
  Stream<List<Workout>> watchRange({
    required DateTime from,
    required DateTime to,
  }) => _items.watch().map((list) {
    final start = dateOnly(from);
    final end = DateTime(to.year, to.month, to.day + 1);
    return list
        .where((w) => !w.startedAt.isBefore(start) && w.startedAt.isBefore(end))
        .toList()
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  });

  Workout _build(
    int id,
    WorkoutType type,
    String? customLabel,
    int durationMinutes,
    DateTime startedAt,
    String? notes,
  ) => Workout(
    id: id,
    type: type,
    customLabel: type == WorkoutType.other ? customLabel : null,
    durationMinutes: durationMinutes,
    startedAt: startedAt,
    notes: notes,
    source: MetricSource.manual,
  );

  @override
  Future<int> addWorkout({
    required WorkoutType type,
    String? customLabel,
    required int durationMinutes,
    required DateTime startedAt,
    String? notes,
  }) async {
    final id = _nextId++;
    _items.value = [
      ..._items.value,
      _build(id, type, customLabel, durationMinutes, startedAt, notes),
    ];
    return id;
  }

  @override
  Future<void> updateWorkout(
    int id, {
    required WorkoutType type,
    String? customLabel,
    required int durationMinutes,
    required DateTime startedAt,
    String? notes,
  }) async {
    _items.value = [
      for (final w in _items.value)
        if (w.id == id)
          _build(id, type, customLabel, durationMinutes, startedAt, notes)
        else
          w,
    ];
  }

  @override
  Future<void> deleteWorkout(int id) async {
    _items.value = _items.value.where((w) => w.id != id).toList();
  }
}

class FakeNutritionRepository implements NutritionRepository {
  FakeNutritionRepository([
    NutritionDailySummary summary = const NutritionDailySummary.empty(),
    List<MealEntry> entries = const [],
    NutritionTargetValues targets = NutritionTargetValues.none,
  ]) : _summary = Live(summary),
       _entries = Live(List.of(entries)),
       _targets = Live(targets);

  final Live<NutritionDailySummary> _summary;
  final Live<List<MealEntry>> _entries;
  final Live<NutritionTargetValues> _targets;
  int _nextId = 100;

  List<MealEntry> get entries => _entries.value;
  NutritionTargetValues get targets => _targets.value;

  /// The date passed to the last [saveTargets] call.
  DateTime? targetsSavedFrom;

  @override
  Stream<NutritionDailySummary> watchDailySummary(DateTime day) =>
      _summary.watch();

  @override
  Stream<List<MealEntry>> watchEntries({
    required DateTime from,
    required DateTime to,
  }) => _entries.watch().map((all) {
    final start = dateOnly(from);
    final end = DateTime(to.year, to.month, to.day + 1);
    return all
        .where((e) => !e.loggedAt.isBefore(start) && e.loggedAt.isBefore(end))
        .toList()
      ..sort((a, b) {
        final c = a.loggedAt.compareTo(b.loggedAt);
        return c != 0 ? c : a.id.compareTo(b.id);
      });
  });

  MealEntry _from(int id, MealEntryDraft d) => MealEntry(
    id: id,
    name: d.name.trim(),
    mealType: d.mealType,
    loggedAt: d.loggedAt,
    nutrients: d.nutrients,
    foodId: d.foodId,
    quantity: d.quantity,
    servingLabel: d.servingLabel,
    servingBaseAmount: d.servingBaseAmount,
    origin: d.origin,
    sourceName: d.sourceName,
    sourceRef: d.sourceRef,
  );

  @override
  Future<int> addEntry(MealEntryDraft draft) async {
    final id = _nextId++;
    _entries.value = [..._entries.value, _from(id, draft)];
    return id;
  }

  @override
  Future<void> updateEntry(int id, MealEntryDraft draft) async {
    _entries.value = [
      for (final e in _entries.value) e.id == id ? _from(id, draft) : e,
    ];
  }

  @override
  Future<void> deleteEntry(int id) async {
    _entries.value = _entries.value.where((e) => e.id != id).toList();
  }

  @override
  Stream<NutritionTargetValues> watchTargets(DateTime day) => _targets.watch();

  @override
  Future<void> saveTargets(
    NutritionTargetValues targets, {
    required DateTime effectiveFrom,
  }) async {
    targetsSavedFrom = effectiveFrom;
    _targets.value = targets;
  }
}

class FakeFoodRepository implements FoodRepository {
  FakeFoodRepository({List<Food> foods = const []})
    : _foods = Live(List.of(foods));

  final Live<List<Food>> _foods;
  final Live<List<FoodDataset>> _datasets = Live(const []);
  int _nextId = 1000;

  List<Food> get foods => _foods.value;
  final List<(FoodDatasetInfo, List<FoodDraft>)> imports = [];

  Food _build(int id, FoodDraft d, {int? datasetId, String? datasetName}) =>
      Food(
        id: id,
        name: d.name.trim(),
        localName: d.localName,
        basis: d.basis,
        per100: d.per100,
        datasetId: datasetId,
        datasetName: datasetName,
        sourceRef: d.sourceRef,
        servings: [
          for (final (i, s) in d.servings.indexed)
            FoodServing(
              id: id * 10 + i,
              label: s.label,
              baseAmount: s.baseAmount,
              isDefault:
                  s.isDefault ||
                  (i == 0 && !d.servings.any((x) => x.isDefault)),
              origin: s.origin,
            ),
        ],
      );

  @override
  Stream<List<String>> watchCategories() => Stream.value(const []);

  @override
  Future<FoodDataset?> datasetNamed(String name) async => null;

  @override
  Future<FoodImportOutcome> replaceBundledDataset(
    FoodDatasetInfo info,
    List<FoodDraft> foods,
  ) => throw UnimplementedError('Not used by the tests that use this fake.');

  @override
  Stream<List<Food>> watchSearch(
    String query, {
    int limit = 50,
    String? category,
    FoodDiet? diet,
  }) {
    final words = query.toLowerCase().split(' ').where((w) => w.isNotEmpty);
    return _foods.watch().map(
      (all) => words.isEmpty
          ? <Food>[]
          : [
              for (final f in all)
                if (words.every(
                  (w) =>
                      f.name.toLowerCase().contains(w) ||
                      (f.localName ?? '').toLowerCase().contains(w),
                ))
                  f,
            ],
    );
  }

  @override
  Stream<List<Food>> watchRecent({int limit = 10}) =>
      Stream.value(const <Food>[]);

  @override
  Future<Food?> getFood(int id) async =>
      _foods.value.where((f) => f.id == id).firstOrNull;

  @override
  Stream<List<Food>> watchCustomFoods() =>
      _foods.watch().map((l) => l.where((f) => f.isCustom).toList());

  @override
  Stream<List<FoodDataset>> watchDatasets() => _datasets.watch();

  @override
  Future<int> addCustomFood(FoodDraft draft) async {
    final id = _nextId++;
    _foods.value = [..._foods.value, _build(id, draft)];
    return id;
  }

  @override
  Future<void> updateCustomFood(int id, FoodDraft draft) async {
    _foods.value = [
      for (final f in _foods.value) f.id == id ? _build(id, draft) : f,
    ];
  }

  @override
  Future<void> deleteFood(int id) async {
    _foods.value = _foods.value.where((f) => f.id != id).toList();
  }

  @override
  Future<FoodImportOutcome> importDataset(
    FoodDatasetInfo info,
    List<FoodDraft> foods,
  ) async {
    imports.add((info, foods));
    final datasetId = _nextId++;
    _foods.value = [
      ..._foods.value,
      for (final d in foods)
        _build(_nextId++, d, datasetId: datasetId, datasetName: info.name),
    ];
    _datasets.value = [
      FoodDataset(
        id: datasetId,
        info: info,
        importedAt: DateTime(2025, 1, 15),
        foodCount: foods.length,
      ),
    ];
    return FoodImportOutcome(
      datasetId: datasetId,
      added: foods.length,
      updated: 0,
    );
  }

  @override
  Future<void> deleteDataset(int id) async {
    _foods.value = _foods.value.where((f) => f.datasetId != id).toList();
    _datasets.value = _datasets.value.where((d) => d.id != id).toList();
  }
}

/// Returns a canned file, or null to simulate cancelling.
class FakeFoodFileSource implements FoodFileSource {
  FakeFoodFileSource([this.file]);

  PickedTextFile? file;

  @override
  Future<PickedTextFile?> pickTextFile() async => file;
}

class FakeScreenTimeRepository implements ScreenTimeRepository {
  FakeScreenTimeRepository([this.state = const ScreenTimePermissionMissing()]);

  ScreenTimeState state;
  int settingsOpened = 0;

  @override
  Future<ScreenTimeState> load() async => state;

  @override
  Future<void> openUsageAccessSettings() async => settingsOpened++;
}

class FakeSettingsRepository implements SettingsRepository {
  final Live<AppThemeMode> _mode = Live(AppThemeMode.system);
  final Live<double?> _height = Live(null);

  double? get currentHeight => _height.value;

  @override
  Stream<AppThemeMode> watchThemeMode() => _mode.watch();

  @override
  Future<void> setThemeMode(AppThemeMode mode) async => _mode.value = mode;

  @override
  Stream<double?> watchHeightCm() => _height.watch();

  @override
  Future<void> setHeightCm(double? heightCm) async => _height.value = heightCm;

  final Live<String?> _booksKey = Live(null);
  String? get currentBooksKey => _booksKey.value;

  @override
  Stream<String?> watchBooksApiKey() => _booksKey.watch();

  final Live<String?> _displayName = Live(null);
  final Live<UnitSystem> _units = Live(UnitSystem.metric);
  final Live<int?> _steps = Live(null);

  @override
  Stream<String?> watchDisplayName() => _displayName.watch();

  @override
  Future<void> setDisplayName(String? name) async => _displayName.value = name;

  @override
  Stream<UnitSystem> watchUnitSystem() => _units.watch();

  @override
  Future<void> setUnitSystem(UnitSystem system) async => _units.value = system;

  @override
  Stream<int?> watchStepsTarget() => _steps.watch();

  @override
  Future<void> setStepsTarget(int? steps) async => _steps.value = steps;

  @override
  Future<void> setBooksApiKey(String? key) async {
    final t = key?.trim();
    _booksKey.value = (t == null || t.isEmpty) ? null : t;
  }
}

/// A scripted network. Responses are used in order. Nothing real is called.
class FakeBooksTransport implements BooksTransport {
  final List<Object> _queue = [];
  final List<Uri> requests = [];

  void respond(String body, {int status = 200}) =>
      _queue.add(BooksHttpResponse(status, body));

  /// The next request throws [error] (for example a SocketException).
  void fail(Object error) => _queue.add(error);

  @override
  Future<BooksHttpResponse> get(Uri uri) async {
    requests.add(uri);
    if (_queue.isEmpty) {
      throw StateError(
        'Unexpected request: ${uri.replace(queryParameters: {})}',
      );
    }
    final next = _queue.removeAt(0);
    if (next is BooksHttpResponse) return next;
    throw next;
  }
}

/// In-memory books and sessions that behave like the Drift versions: the same
/// duplicate rules, overlap rules and progress rules.
class FakeLearningStore {
  FakeLearningStore({
    List<PersonalBook> books = const [],
    List<ReadingSession> sessions = const [],
  }) : books = Live(List.of(books)),
       sessions = Live(List.of(sessions));

  final Live<List<PersonalBook>> books;
  final Live<List<ReadingSession>> sessions;
  int nextId = 100;
}

PersonalBook _applyUpdate(PersonalBook b, BookProgressUpdate u) => PersonalBook(
  id: b.id,
  title: b.title,
  author: b.author,
  totalPages: b.totalPages,
  currentPage: u.currentPage,
  startDate: u.startDate,
  completedDate: u.completedDate,
  status: u.status,
  coverUrl: b.coverUrl,
  description: b.description,
  publisher: b.publisher,
  publishedDate: b.publishedDate,
  isbn10: b.isbn10,
  isbn13: b.isbn13,
  notes: b.notes,
  rating: b.rating,
  isFavourite: b.isFavourite,
  volumeId: b.volumeId,
);

PersonalBook _fromDraft(int id, BookDraft d) => PersonalBook(
  id: id,
  title: d.title.trim(),
  author: d.author,
  totalPages: d.totalPages,
  currentPage: d.currentPage,
  startDate: d.startDate,
  completedDate: d.completedDate,
  status: d.status,
  coverUrl: d.coverUrl,
  description: d.description,
  publisher: d.publisher,
  publishedDate: d.publishedDate,
  isbn10: d.isbn10,
  isbn13: d.isbn13,
  notes: d.notes,
  rating: d.rating,
  isFavourite: d.isFavourite,
  volumeId: d.volumeId,
);

class FakeBookRepository implements BookRepository {
  FakeBookRepository(this.store);
  final FakeLearningStore store;

  List<PersonalBook> get books => store.books.value;

  @override
  Stream<List<PersonalBook>> watchBooks() => store.books.watch().map(
    (l) => [...l]
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase())),
  );

  @override
  Stream<PersonalBook?> watchBook(int id) =>
      store.books.watch().map((l) => l.where((b) => b.id == id).firstOrNull);

  @override
  Future<PersonalBook?> getBook(int id) async =>
      books.where((b) => b.id == id).firstOrNull;

  @override
  Future<PersonalBook?> findDuplicate({
    String? volumeId,
    String? isbn10,
    String? isbn13,
  }) async {
    final isbns = {
      if (isbn10 != null && isbn10.isNotEmpty) isbn10,
      if (isbn13 != null && isbn13.isNotEmpty) isbn13,
    };
    for (final b in books) {
      if (volumeId != null && b.volumeId == volumeId) return b;
      if (b.isbn10 != null && isbns.contains(b.isbn10)) return b;
      if (b.isbn13 != null && isbns.contains(b.isbn13)) return b;
    }
    return null;
  }

  @override
  Future<AddBookResult> addBook(BookDraft draft) async {
    final dup = await findDuplicate(
      volumeId: draft.volumeId,
      isbn10: draft.isbn10,
      isbn13: draft.isbn13,
    );
    if (dup != null) return AddBookResult.duplicate(dup);
    final id = store.nextId++;
    store.books.value = [...books, _fromDraft(id, draft)];
    return AddBookResult.added(id);
  }

  @override
  Future<void> updateBook(int id, BookDraft draft) async {
    store.books.value = [
      for (final b in books) b.id == id ? _fromDraft(id, draft) : b,
    ];
  }

  @override
  Future<void> deleteBook(int id) async {
    store.books.value = books.where((b) => b.id != id).toList();
    // Sessions stay, detached from the book.
    store.sessions.value = [
      for (final s in store.sessions.value)
        s.bookId == id
            ? ReadingSession(
                id: s.id,
                bookId: null,
                bookTitle: s.bookTitle,
                date: s.date,
                startPage: s.startPage,
                endPage: s.endPage,
                durationMinutes: s.durationMinutes,
                notes: s.notes,
              )
            : s,
    ];
  }

  @override
  Future<void> setFavourite(int id, bool value) async {
    store.books.value = [
      for (final b in books)
        b.id == id
            ? PersonalBook(
                id: b.id,
                title: b.title,
                author: b.author,
                totalPages: b.totalPages,
                currentPage: b.currentPage,
                startDate: b.startDate,
                completedDate: b.completedDate,
                status: b.status,
                coverUrl: b.coverUrl,
                description: b.description,
                publisher: b.publisher,
                publishedDate: b.publishedDate,
                isbn10: b.isbn10,
                isbn13: b.isbn13,
                notes: b.notes,
                rating: b.rating,
                isFavourite: value,
                volumeId: b.volumeId,
              )
            : b,
    ];
  }

  @override
  Future<void> setStatus(
    int id,
    BookStatus status, {
    required DateTime today,
  }) async {
    store.books.value = [
      for (final b in books)
        b.id == id
            ? _applyUpdate(b, BookProgressRules.withStatus(b, status, today))
            : b,
    ];
  }

  @override
  Future<void> setCurrentPage(
    int id,
    int page, {
    required DateTime today,
  }) async {
    store.books.value = [
      for (final b in books)
        b.id == id
            ? _applyUpdate(b, BookProgressRules.withPage(b, page, today))
            : b,
    ];
  }
}

class FakeReadingSessionRepository implements ReadingSessionRepository {
  FakeReadingSessionRepository(this.store);
  final FakeLearningStore store;

  List<ReadingSession> get sessions => store.sessions.value;

  List<ReadingSession> _sorted(Iterable<ReadingSession> l) =>
      l.toList()..sort((a, b) {
        final c = b.date.compareTo(a.date);
        return c != 0 ? c : b.id.compareTo(a.id);
      });

  @override
  Stream<List<ReadingSession>> watchAll() =>
      store.sessions.watch().map(_sorted);

  @override
  Stream<List<ReadingSession>> watchForBook(int bookId) => store.sessions
      .watch()
      .map((l) => _sorted(l.where((s) => s.bookId == bookId)));

  ReadingSession? _conflict(int bookId, ReadingSessionDraft d, {int? exclude}) {
    for (final s in sessions) {
      if (s.bookId == bookId &&
          s.id != exclude &&
          s.date == dateOnly(d.date) &&
          s.startPage < d.endPage &&
          s.endPage > d.startPage) {
        return s;
      }
    }
    return null;
  }

  @override
  Future<int> logSession(int bookId, ReadingSessionDraft draft) async {
    final book = store.books.value.where((b) => b.id == bookId).firstOrNull;
    if (book == null) throw const BookNotFound();
    final clash = _conflict(bookId, draft);
    if (clash != null) throw SessionConflict(clash);
    final id = store.nextId++;
    store.sessions.value = [
      ...sessions,
      ReadingSession(
        id: id,
        bookId: bookId,
        bookTitle: book.title,
        date: dateOnly(draft.date),
        startPage: draft.startPage,
        endPage: draft.endPage,
        durationMinutes: draft.durationMinutes,
        notes: draft.notes,
      ),
    ];
    final u = BookProgressRules.afterSession(
      book,
      endPage: draft.endPage,
      day: draft.date,
    );
    store.books.value = [
      for (final b in store.books.value)
        b.id == bookId ? _applyUpdate(b, u) : b,
    ];
    return id;
  }

  @override
  Future<void> updateSession(int id, ReadingSessionDraft draft) async {
    final s = sessions.where((s) => s.id == id).firstOrNull;
    if (s == null) return;
    if (s.bookId != null) {
      final clash = _conflict(s.bookId!, draft, exclude: id);
      if (clash != null) throw SessionConflict(clash);
    }
    store.sessions.value = [
      for (final x in sessions)
        x.id == id
            ? ReadingSession(
                id: id,
                bookId: x.bookId,
                bookTitle: x.bookTitle,
                date: dateOnly(draft.date),
                startPage: draft.startPage,
                endPage: draft.endPage,
                durationMinutes: draft.durationMinutes,
                notes: draft.notes,
              )
            : x,
    ];
  }

  @override
  Future<void> deleteSession(int id) async {
    store.sessions.value = sessions.where((s) => s.id != id).toList();
  }
}

class FakeReadingGoalRepository implements ReadingGoalRepository {
  FakeReadingGoalRepository([ReadingGoals goals = ReadingGoals.none])
    : _goals = Live(goals);

  final Live<ReadingGoals> _goals;
  ReadingGoals get goals => _goals.value;

  @override
  Stream<ReadingGoals> watchGoals() => _goals.watch();

  @override
  Future<void> saveGoals(ReadingGoals goals) async => _goals.value = goals;
}

/// Scripted catalogue. Queue results or failures, then inspect [searches].
class FakeBookCatalogRepository implements BookCatalogRepository {
  final List<Object> _queue = [];
  final List<({String query, int startIndex, bool force})> searches = [];
  final Map<String, BookVolume> cached = {};

  void queueResult(BookSearchResult r) => _queue.add(r);
  void queueFailure(BookCatalogFailure f) => _queue.add(f);

  @override
  Future<BookSearchResult> search(
    String query, {
    int startIndex = 0,
    bool forceRefresh = false,
  }) async {
    searches.add((query: query, startIndex: startIndex, force: forceRefresh));
    if (_queue.isEmpty) throw StateError('No scripted result for "$query"');
    final next = _queue.removeAt(0);
    if (next is BookCatalogFailure) throw next;
    return next as BookSearchResult;
  }

  @override
  Future<BookVolume?> cachedVolume(String volumeId) async => cached[volumeId];
}

/// In-memory usage history. Mirrors the real repository's save rules.
class FakeUsageHistoryRepository implements UsageHistoryRepository {
  FakeUsageHistoryRepository({
    List<UsageDay> days = const [],
    List<UsageGoal> goals = const [],
    UsageAlertSettings settings = const UsageAlertSettings(),
  }) : _days = Live(List.of(days)),
       _goals = Live(List.of(goals)),
       _settings = Live(settings);

  final Live<List<UsageDay>> _days;
  final Live<List<UsageGoal>> _goals;
  final Live<UsageAlertSettings> _settings;

  List<UsageDay> get days => _days.value;
  List<UsageGoal> get goals => _goals.value;
  UsageAlertSettings get settings => _settings.value;

  @override
  Stream<List<UsageDay>> watchDays(DateTime from, DateTime to) =>
      _days.watch().map(
        (all) => all
            .where((d) => !d.day.isBefore(from) && !d.day.isAfter(to))
            .toList(),
      );

  @override
  Future<Map<String, UsageSnapshotSource>> snapshotSources(
    DateTime from,
    DateTime to,
  ) async => {
    for (final d in _days.value)
      if (!d.day.isBefore(from) && !d.day.isAfter(to)) dayKey(d.day): d.source,
  };

  @override
  Future<void> saveDay(UsageDay day) async {
    final list = [..._days.value];
    list.removeWhere((d) => d.day == day.day);
    list.add(day);
    list.sort((a, b) => a.day.compareTo(b.day));
    _days.value = list;
  }

  @override
  Stream<DateTime?> watchHistoryStart() => _days.watch().map(
    (all) => all.isEmpty
        ? null
        : all.map((d) => d.day).reduce((a, b) => a.isBefore(b) ? a : b),
  );

  @override
  Stream<List<KnownUsageApp>> watchKnownApps() => _days.watch().map((all) {
    final seen = <String, String>{};
    for (final d in all) {
      for (final a in d.apps) {
        seen[a.packageName] = a.label;
      }
    }
    return [
      for (final e in seen.entries)
        KnownUsageApp(packageName: e.key, label: e.value),
    ];
  });

  @override
  Stream<List<UsageGoal>> watchGoals() => _goals.watch();

  @override
  Future<List<UsageGoal>> getGoals() async => _goals.value;

  @override
  Future<void> saveGoal(UsageGoal goal) async {
    _goals.value = [..._goals.value.where((g) => g.key != goal.key), goal];
  }

  @override
  Future<void> deleteGoal(String key) async {
    _goals.value = _goals.value.where((g) => g.key != key).toList();
  }

  @override
  Stream<UsageAlertSettings> watchAlertSettings() => _settings.watch();

  @override
  Future<UsageAlertSettings> getAlertSettings() async => _settings.value;

  @override
  Future<void> saveAlertSettings(UsageAlertSettings settings) async {
    final error = UsageAlertSettings.validate(
      thresholdMinutes: settings.thresholdMinutes,
      minBreakMinutes: settings.minBreakMinutes,
    );
    if (error != null) throw ArgumentError(error);
    _settings.value = settings;
  }
}

/// Records what would be sent to Android and returns scripted answers.
class FakeUsageMonitorRepository implements UsageMonitorRepository {
  FakeUsageMonitorRepository({
    this.usageAccess = true,
    this.access = NotificationAccess.granted,
    this.afterRequest = NotificationAccess.granted,
  });

  bool usageAccess;
  NotificationAccess access;

  /// What the system prompt results in when [access] is denied.
  NotificationAccess afterRequest;

  final List<UsageMonitorConfig> synced = [];
  int permissionRequests = 0;
  int notificationSettingsOpened = 0;
  UsageMonitorStatus currentStatus = const UsageMonitorStatus();

  @override
  Future<void> sync(UsageMonitorConfig config) async => synced.add(config);

  @override
  Future<UsageMonitorStatus> status() async => currentStatus;

  @override
  Future<NotificationAccess> notificationAccess() async => access;

  @override
  Future<NotificationAccess> requestNotificationPermission() async {
    permissionRequests++;
    access = afterRequest;
    return access;
  }

  @override
  Future<void> openNotificationSettings() async => notificationSettingsOpened++;

  @override
  Future<bool> hasUsageAccess() async => usageAccess;
}

/// Returns canned figures and records what was asked for.
class FakeInsightsRepository implements InsightsRepository {
  FakeInsightsRepository([this.data = const InsightsRawData.empty()]);

  InsightsRawData data;

  /// When set, `load` throws it.
  Object? error;
  final List<DatePeriod> requested = [];

  @override
  Future<InsightsRawData> load(DatePeriod span) async {
    requested.add(span);
    final e = error;
    if (e != null) throw e;
    return data;
  }
}

/// In-memory [KeyValueStore] so widget tests never open the database file.
class FakeKeyValueStore implements KeyValueStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}
