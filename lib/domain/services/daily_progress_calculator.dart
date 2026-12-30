import '../models/habit.dart';
import '../models/priority.dart';

/// Result of a daily progress calculation, with its inputs broken down.
class DailyProgress {
  const DailyProgress({
    required this.habitsCompleted,
    required this.habitsTotal,
    required this.prioritiesCompleted,
    required this.prioritiesTotal,
  });

  final int habitsCompleted;
  final int habitsTotal;
  final int prioritiesCompleted;
  final int prioritiesTotal;

  int get completed => habitsCompleted + prioritiesCompleted;
  int get total => habitsTotal + prioritiesTotal;

  /// True when nothing has been configured for the day.
  bool get isEmpty => total == 0;

  /// 0..1. Zero when [isEmpty].
  double get fraction => isEmpty ? 0 : completed / total;

  /// Whole percent, rounded to the nearest integer.
  int get percent => (fraction * 100).round();
}

/// Strategy for turning today's records into progress. Swap the implementation
/// to change the formula without touching the UI.
abstract interface class DailyProgressCalculator {
  DailyProgress calculate({
    required List<HabitEntry> habits,
    required List<Priority> priorities,
  });
}

/// Every habit and priority counts equally.
class EqualWeightProgressCalculator implements DailyProgressCalculator {
  const EqualWeightProgressCalculator();

  @override
  DailyProgress calculate({
    required List<HabitEntry> habits,
    required List<Priority> priorities,
  }) {
    return DailyProgress(
      habitsCompleted: habits.where((h) => h.completed).length,
      habitsTotal: habits.length,
      prioritiesCompleted: priorities.where((p) => p.isCompleted).length,
      prioritiesTotal: priorities.length,
    );
  }
}
