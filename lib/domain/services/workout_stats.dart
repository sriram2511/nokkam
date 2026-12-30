import '../../core/utils/date_utils.dart';
import '../models/workout.dart';

class WorkoutWeek {
  const WorkoutWeek({required this.count, required this.minutes});

  final int count;
  final int minutes;
}

/// Workout totals for the 7 days ending today and the 7 days before.
class WorkoutWeekComparison {
  const WorkoutWeekComparison({required this.current, required this.previous});

  final WorkoutWeek current;
  final WorkoutWeek previous;
}

abstract final class WorkoutStats {
  static WorkoutWeekComparison compare(List<Workout> workouts, DateTime today) {
    final end = dateOnly(today);
    final curStart = DateTime(end.year, end.month, end.day - 6);
    final prevStart = DateTime(end.year, end.month, end.day - 13);
    return WorkoutWeekComparison(
      current: _total(workouts, curStart, end),
      previous: _total(
        workouts,
        prevStart,
        DateTime(end.year, end.month, end.day - 7),
      ),
    );
  }

  static WorkoutWeek _total(List<Workout> all, DateTime from, DateTime to) {
    var count = 0;
    var minutes = 0;
    for (final w in all) {
      final day = dateOnly(w.startedAt);
      if (day.isBefore(from) || day.isAfter(to)) continue;
      count++;
      minutes += w.durationMinutes;
    }
    return WorkoutWeek(count: count, minutes: minutes);
  }
}
