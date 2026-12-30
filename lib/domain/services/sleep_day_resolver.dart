import 'dart:math' as math;

import '../models/sleep.dart';

/// The sleep that counts toward one wake day.
class SleepDay {
  const SleepDay({
    required this.main,
    required this.naps,
    required this.duplicates,
    required this.minutesById,
  });

  /// The longest counted session, or null when no session counts.
  final SleepSession? main;

  /// Other counted sessions, oldest first.
  final List<SleepSession> naps;

  /// Sessions left out because they mostly overlap a counted session. They
  /// stay stored and are shown as not counted.
  final List<SleepSession> duplicates;

  /// Minutes that count for each counted session, after overlaps are removed.
  final Map<int, double> minutesById;

  /// Main sleep and naps together. Null when nothing counts.
  double? get totalMinutes => main == null
      ? null
      : minutesById.values.fold<double>(0, (sum, m) => sum + m);

  bool get isEmpty => main == null;
}

/// Decides which stored sessions count toward a day, so overlapping records
/// from two providers are never added together.
///
/// Rules:
///  * Sessions with stages are considered first, then longer asleep time.
///  * A session that overlaps a counted session for at least 30% of the
///    shorter of the two is a duplicate and is not counted.
///  * A session with a smaller overlap is counted. Its overlap minutes are
///    taken off its asleep time.
///  * The counted session with the longest time in bed is the main sleep. The
///    others are naps.
abstract final class SleepDayResolver {
  static const duplicateOverlapShare = 0.3;

  static SleepDay resolve(List<SleepSession> sessions) {
    final ordered = [...sessions]
      ..sort((a, b) {
        if (a.hasStages != b.hasStages) return a.hasStages ? -1 : 1;
        final byAsleep = b.asleepMinutes.compareTo(a.asleepMinutes);
        return byAsleep != 0 ? byAsleep : a.startAt.compareTo(b.startAt);
      });

    final counted = <SleepSession>[];
    final minutes = <int, double>{};
    final duplicates = <SleepSession>[];

    for (final s in ordered) {
      var overlap = 0.0;
      var duplicate = false;
      for (final c in counted) {
        final shared = _overlapMinutes(s, c);
        if (shared <= 0) continue;
        overlap += shared;
        final shorter = math.min(s.inBed.inSeconds, c.inBed.inSeconds) / 60;
        if (shared >= shorter * duplicateOverlapShare) duplicate = true;
      }
      if (duplicate) {
        duplicates.add(s);
        continue;
      }
      counted.add(s);
      minutes[s.id] = math.max(0, s.asleepMinutes - overlap);
    }

    if (counted.isEmpty) {
      return SleepDay(
        main: null,
        naps: const [],
        duplicates: duplicates,
        minutesById: const {},
      );
    }

    final main = counted.reduce((a, b) {
      final byLength = b.inBed.compareTo(a.inBed);
      if (byLength != 0) return byLength < 0 ? a : b;
      return b.endAt.isAfter(a.endAt) ? b : a;
    });
    final naps = [
      for (final s in counted)
        if (!identical(s, main)) s,
    ]..sort((a, b) => a.startAt.compareTo(b.startAt));

    return SleepDay(
      main: main,
      naps: naps,
      duplicates: duplicates..sort((a, b) => a.startAt.compareTo(b.startAt)),
      minutesById: minutes,
    );
  }

  static double _overlapMinutes(SleepSession a, SleepSession b) {
    final start = a.startAt.isAfter(b.startAt) ? a.startAt : b.startAt;
    final end = a.endAt.isBefore(b.endAt) ? a.endAt : b.endAt;
    final seconds = end.difference(start).inSeconds;
    return seconds <= 0 ? 0 : seconds / 60;
  }
}
