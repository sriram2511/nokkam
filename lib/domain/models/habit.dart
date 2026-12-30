/// Bitmask with every weekday set. Monday is bit 0, Sunday is bit 6.
const int allWeekdays = 127;

/// The bit for a `DateTime.weekday` value (1 = Monday ... 7 = Sunday).
int weekdayBit(int weekday) => 1 << (weekday - 1);

bool maskIncludes(int mask, int weekday) => mask & weekdayBit(weekday) != 0;

/// Builds a mask from `DateTime.weekday` values.
int maskFromWeekdays(Iterable<int> weekdays) =>
    weekdays.fold(0, (mask, d) => mask | weekdayBit(d));

/// The `DateTime.weekday` values in [mask], Monday first.
List<int> weekdaysFromMask(int mask) => [
  for (var d = 1; d <= 7; d++)
    if (maskIncludes(mask, d)) d,
];

/// A mask is valid when it selects at least one weekday and nothing beyond.
bool isValidWeekdayMask(int mask) => mask > 0 && mask <= allWeekdays;

const _shortDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String shortWeekdayName(int weekday) => _shortDays[weekday - 1];

/// `Every day`, `Weekdays`, `Weekends`, or `Mon, Wed, Fri`.
String describeSchedule(int mask) {
  if (mask == allWeekdays) return 'Every day';
  if (mask == 31) return 'Weekdays';
  if (mask == 96) return 'Weekends';
  return weekdaysFromMask(mask).map(shortWeekdayName).join(', ');
}

enum HabitCategory {
  health('Health'),
  learning('Learning'),
  work('Work'),
  mindfulness('Mindfulness'),
  personal('Personal'),
  other('Other');

  const HabitCategory(this.label);
  final String label;

  static HabitCategory fromName(String? name) => HabitCategory.values
      .firstWhere((c) => c.name == name, orElse: () => HabitCategory.other);
}

class Habit {
  const Habit({
    required this.id,
    required this.name,
    this.description,
    this.category = HabitCategory.other,
    this.weekdayMask = allWeekdays,
    this.startDate,
    this.isActive = true,
    this.isArchived = false,
  });

  final int id;
  final String name;
  final String? description;
  final HabitCategory category;

  /// Weekdays the habit is scheduled on. See [maskIncludes].
  final int weekdayMask;

  /// First day the habit counts, as a local date. Null means it applies from
  /// the earliest recorded completion.
  final DateTime? startDate;

  /// False while paused. A paused habit leaves the daily list but keeps its
  /// history.
  final bool isActive;

  /// Hidden from every active list. History stays available.
  final bool isArchived;

  bool get isDaily => weekdayMask == allWeekdays;

  /// True when the habit should appear in daily lists.
  bool get isListed => isActive && !isArchived;
}

/// A habit together with whether it is completed on a specific day.
class HabitEntry {
  const HabitEntry({required this.habit, required this.completed});

  final Habit habit;
  final bool completed;
}
