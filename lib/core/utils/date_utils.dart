const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// Strips the time of day. Operates in the DateTime's own (local) zone.
DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// [d] moved by [days] calendar days. Uses calendar arithmetic, so daylight
/// saving changes never shift the result off midnight.
DateTime addDays(DateTime d, int days) =>
    DateTime(d.year, d.month, d.day + days);

/// The Monday of the week containing [d], at local midnight.
DateTime mondayOf(DateTime d) => addDays(dateOnly(d), 1 - d.weekday);

/// Calendar days from [a] to [b] (negative when [b] is earlier). Unlike
/// `Duration.inDays` on local midnights, this is exact across daylight
/// saving changes.
int calendarDaysBetween(DateTime a, DateTime b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

/// Stable local-calendar-day key, e.g. `2025-01-31`. Used for per-day records.
String dayKey(DateTime d) {
  final y = d.year.toString().padLeft(4, '0');
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '$y-$m-$day';
}

/// The inverse of [dayKey]: `2025-01-31` to local midnight. Null for null or
/// malformed input.
DateTime? parseDayKey(String? key) {
  if (key == null) return null;
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(key);
  if (m == null) return null;
  return DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}

/// e.g. `Monday, 22 December`.
String formatLongDate(DateTime d) =>
    '${_weekdays[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]}';

/// e.g. `22 Dec` or `22 Dec 2024` when the year differs from [today].
String formatShortDate(DateTime d, {DateTime? today}) {
  final base = '${d.day} ${_months[d.month - 1].substring(0, 3)}';
  if (today != null && today.year != d.year) return '$base ${d.year}';
  return base;
}

/// `Today`, `Yesterday`, otherwise a short date.
String relativeDayLabel(DateTime date, DateTime now) {
  final days = dateOnly(now).difference(dateOnly(date)).inDays;
  if (days == 0) return 'Today';
  if (days == 1) return 'Yesterday';
  return formatShortDate(date, today: now);
}

/// Time-of-day greeting and a short supporting line.
class Greeting {
  const Greeting(this.title, this.subtitle);
  final String title;
  final String subtitle;

  factory Greeting.forTime(DateTime now) {
    final h = now.hour;
    if (h >= 5 && h < 12) {
      return const Greeting(
        'Good morning.',
        'Make today count. One step at a time.',
      );
    }
    if (h >= 12 && h < 17) {
      return const Greeting(
        'Good afternoon.',
        'Keep your momentum. Stay on course.',
      );
    }
    if (h >= 17 && h < 22) {
      return const Greeting(
        'Good evening.',
        'Finish well. Reflect on what mattered.',
      );
    }
    return const Greeting(
      'Good night.',
      'Rest well. Tomorrow is a fresh start.',
    );
  }
}

/// `1h 05m`, `42m`, or `0m`.
String formatDuration(Duration d) {
  final totalMinutes = d.inMinutes;
  final h = totalMinutes ~/ 60;
  final m = totalMinutes % 60;
  if (h == 0) return '${m}m';
  return '${h}h ${m.toString().padLeft(2, '0')}m';
}

/// Thousands separator without pulling in `intl`: `12345` -> `12,345`.
String formatInt(num value) {
  final s = value.round().abs().toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return value < 0 ? '-$buf' : buf.toString();
}

/// One decimal at most, no trailing zero: `72.0` -> `72`, `72.46` -> `72.5`.
String trimDecimal(double v) {
  final s = v.toStringAsFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}
