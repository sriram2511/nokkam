enum RoutineKind {
  morning('Morning'),
  evening('Evening'),
  custom('Custom');

  const RoutineKind(this.label);
  final String label;

  static RoutineKind fromName(String? name) => RoutineKind.values.firstWhere(
    (k) => k.name == name,
    orElse: () => RoutineKind.custom,
  );
}

class Routine {
  const Routine({required this.id, required this.name, required this.kind});

  final int id;
  final String name;
  final RoutineKind kind;
}

class RoutineStep {
  const RoutineStep({
    required this.id,
    required this.routineId,
    required this.title,
    required this.sortOrder,
  });

  final int id;
  final int routineId;
  final String title;
  final int sortOrder;
}

class RoutineStepEntry {
  const RoutineStepEntry({required this.step, required this.completed});

  final RoutineStep step;
  final bool completed;
}

/// A routine with its steps in order and their completion for one day.
class RoutineDay {
  const RoutineDay({required this.routine, required this.steps});

  final Routine routine;
  final List<RoutineStepEntry> steps;

  int get total => steps.length;
  int get completedCount => steps.where((s) => s.completed).length;

  /// A routine with no steps is never complete.
  bool get isComplete => total > 0 && completedCount == total;

  /// 0..1. Zero when there are no steps.
  double get fraction => total == 0 ? 0 : completedCount / total;
}

/// One completed step on one day. Rows are kept even after a step is removed.
class RoutineStepCompletion {
  const RoutineStepCompletion({
    required this.stepId,
    required this.routineId,
    required this.date,
  });

  final int stepId;
  final int routineId;
  final DateTime date;
}
