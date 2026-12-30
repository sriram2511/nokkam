import '../../core/utils/date_utils.dart';
import '../models/book.dart';

/// Totals for a span of days.
class PeriodSummary {
  const PeriodSummary({
    required this.from,
    required this.to,
    required this.pages,
    required this.sessions,
    required this.daysRead,
    required this.minutes,
  });

  final DateTime from;
  final DateTime to;
  final int pages;
  final int sessions;
  final int daysRead;

  /// Sum of the durations that were entered. Sessions without one add nothing.
  final int minutes;
}

class DayReading {
  const DayReading({
    required this.day,
    required this.pages,
    required this.sessions,
  });

  final DateTime day;
  final int pages;
  final int sessions;
}

class BookReading {
  const BookReading({
    required this.bookId,
    required this.title,
    required this.pages,
    required this.sessions,
    required this.lastRead,
  });

  final int? bookId;
  final String title;
  final int pages;
  final int sessions;
  final DateTime lastRead;
}

/// Everything derived from reading sessions. Sessions are the only source:
/// nothing here reads a book's current page. Each session counts once.
class ReadingStats {
  ReadingStats._({
    required this.today,
    required this.goals,
    required this.pagesToday,
    required this.pagesThisWeek,
    required this.totalPages,
    required this.totalSessions,
    required this.currentStreak,
    required this.longestStreak,
    required this.days,
  });

  factory ReadingStats.compute(
    List<ReadingSession> sessions, {
    required DateTime today,
    ReadingGoals goals = ReadingGoals.none,
  }) {
    final t = dateOnly(today);
    final days = dailyTotals(sessions);
    final weekStart = ReadingMath.weekStart(t);
    var pagesToday = 0;
    var week = 0;
    var total = 0;
    for (final d in days) {
      total += d.pages;
      if (d.day == t) pagesToday = d.pages;
      if (!d.day.isBefore(weekStart) && !d.day.isAfter(t)) week += d.pages;
    }
    final streaks = ReadingStreaks.compute([
      for (final d in days)
        if (d.pages > 0) d.day,
    ], today: t);
    return ReadingStats._(
      today: t,
      goals: goals,
      pagesToday: pagesToday,
      pagesThisWeek: week,
      totalPages: total,
      totalSessions: sessions.length,
      currentStreak: streaks.current,
      longestStreak: streaks.longest,
      days: days,
    );
  }

  final DateTime today;
  final ReadingGoals goals;
  final int pagesToday;
  final int pagesThisWeek;
  final int totalPages;
  final int totalSessions;
  final int currentStreak;
  final int longestStreak;

  /// Days with at least one session, newest first.
  final List<DayReading> days;

  /// 0..1, or null with no daily goal.
  double? get dailyFraction => _fraction(pagesToday, goals.dailyPages);
  double? get weeklyFraction => _fraction(pagesThisWeek, goals.weeklyPages);

  bool get dailyGoalMet =>
      goals.dailyPages != null && pagesToday >= goals.dailyPages!;
  bool get weeklyGoalMet =>
      goals.weeklyPages != null && pagesThisWeek >= goals.weeklyPages!;

  static double? _fraction(int value, int? goal) =>
      goal == null || goal <= 0 ? null : (value / goal).clamp(0.0, 1.0);

  /// Pages and sessions per local day, newest first. Days with sessions only.
  static List<DayReading> dailyTotals(List<ReadingSession> sessions) {
    final pages = <DateTime, int>{};
    final count = <DateTime, int>{};
    for (final s in sessions) {
      final d = dateOnly(s.date);
      pages[d] = (pages[d] ?? 0) + s.pagesRead;
      count[d] = (count[d] ?? 0) + 1;
    }
    final keys = pages.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final k in keys)
        DayReading(day: k, pages: pages[k]!, sessions: count[k]!),
    ];
  }

  /// Totals for the inclusive span [from]..[to].
  static PeriodSummary summarise(
    List<ReadingSession> sessions, {
    required DateTime from,
    required DateTime to,
  }) {
    final a = dateOnly(from);
    final b = dateOnly(to);
    var pages = 0;
    var count = 0;
    var minutes = 0;
    final days = <DateTime>{};
    for (final s in sessions) {
      final d = dateOnly(s.date);
      if (d.isBefore(a) || d.isAfter(b)) continue;
      pages += s.pagesRead;
      count++;
      minutes += s.durationMinutes ?? 0;
      if (s.pagesRead > 0) days.add(d);
    }
    return PeriodSummary(
      from: a,
      to: b,
      pages: pages,
      sessions: count,
      daysRead: days.length,
      minutes: minutes,
    );
  }

  /// Pages per book, most recently read first. Sessions of deleted books are
  /// grouped by the title they were logged under.
  static List<BookReading> byBook(List<ReadingSession> sessions) {
    final map = <String, _BookAcc>{};
    for (final s in sessions) {
      final key = s.bookId != null ? 'id:${s.bookId}' : 'title:${s.bookTitle}';
      final acc = map.putIfAbsent(
        key,
        () => _BookAcc(s.bookId, s.bookTitle, dateOnly(s.date)),
      );
      acc.pages += s.pagesRead;
      acc.sessions++;
      final d = dateOnly(s.date);
      if (d.isAfter(acc.lastRead)) acc.lastRead = d;
    }
    final out = [
      for (final a in map.values)
        BookReading(
          bookId: a.bookId,
          title: a.title,
          pages: a.pages,
          sessions: a.sessions,
          lastRead: a.lastRead,
        ),
    ]..sort((a, b) => b.lastRead.compareTo(a.lastRead));
    return out;
  }
}

class _BookAcc {
  _BookAcc(this.bookId, this.title, this.lastRead);
  final int? bookId;
  final String title;
  DateTime lastRead;
  int pages = 0;
  int sessions = 0;
}

class Streaks {
  const Streaks({required this.current, required this.longest});
  final int current;
  final int longest;
}

/// A streak is a run of consecutive local days, each with reading logged.
/// It does not depend on any goal.
abstract final class ReadingStreaks {
  static DateTime _next(DateTime d) => DateTime(d.year, d.month, d.day + 1);
  static DateTime _prev(DateTime d) => DateTime(d.year, d.month, d.day - 1);

  /// [readDays] may contain duplicates and any order.
  ///
  /// The current streak counts back from today. If nothing is logged today
  /// yet, it counts back from yesterday, so the streak is still alive until
  /// the day ends.
  static Streaks compute(
    Iterable<DateTime> readDays, {
    required DateTime today,
  }) {
    final days = {for (final d in readDays) dateOnly(d)};
    if (days.isEmpty) return const Streaks(current: 0, longest: 0);
    final t = dateOnly(today);

    var current = 0;
    var cursor = days.contains(t) ? t : _prev(t);
    while (days.contains(cursor)) {
      current++;
      cursor = _prev(cursor);
    }

    final sorted = days.toList()..sort();
    var longest = 1;
    var run = 1;
    for (var i = 1; i < sorted.length; i++) {
      if (sorted[i] == _next(sorted[i - 1])) {
        run++;
      } else {
        run = 1;
      }
      if (run > longest) longest = run;
    }
    return Streaks(current: current, longest: longest);
  }
}
