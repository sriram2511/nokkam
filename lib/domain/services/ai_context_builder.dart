import '../../core/utils/date_utils.dart';
import '../models/ai.dart';
import '../models/insights.dart';
import '../models/insights_range.dart';
import '../models/meal.dart';
import '../models/nutrients.dart';
import '../repositories/repositories.dart';
import 'habit_stats.dart';
import 'insights_engine.dart';

/// Prepares the structured figures for one question, from local data only.
///
/// - It reads just what the planned topics need. A weight question builds no
///   nutrition section, and so on.
/// - Figures come from [InsightsEngine], the habit statistics and the stored
///   meals, so they match the rest of the app.
/// - It sends aggregates. No notes, food names, book titles, app names, goal
///   titles or raw rows. Habit names are included only when the question is
///   about habits, because the answer is a list of them.
/// - Where data is missing or too thin, the section says so. Nothing is
///   estimated.
class AiContextBuilder {
  AiContextBuilder({required this._insights, required this._nutrition});

  final InsightsRepository _insights;
  final NutritionRepository _nutrition;

  /// How many habits are listed in a habits answer.
  static const maxHabitsListed = 5;

  /// Resolves [kind] to dates. Weeks, months and three months match the
  /// Insights page, so the same range gives the same figures.
  static AiPeriod resolvePeriod(
    AiPeriodKind kind,
    DateTime today, {
    bool assumed = false,
  }) {
    final t = dateOnly(today);
    switch (kind) {
      case AiPeriodKind.today:
        return AiPeriod(kind: kind, current: DatePeriod(t, t));
      case AiPeriodKind.yesterday:
        final y = addDays(t, -1);
        return AiPeriod(kind: kind, current: DatePeriod(y, y));
      case AiPeriodKind.week:
        final r = InsightsRange.week(t);
        return AiPeriod(
          kind: kind,
          current: r.current,
          previous: r.previous,
          assumed: assumed,
        );
      case AiPeriodKind.month:
        final r = InsightsRange.month(t);
        return AiPeriod(
          kind: kind,
          current: r.current,
          previous: r.previous,
          assumed: assumed,
        );
      case AiPeriodKind.threeMonths:
        final r = InsightsRange.threeMonths(t);
        return AiPeriod(
          kind: kind,
          current: r.current,
          previous: r.previous,
          assumed: assumed,
        );
    }
  }

  static InsightsRange _rangeFor(AiPeriodKind kind, DateTime today) =>
      switch (kind) {
        AiPeriodKind.week => InsightsRange.week(today),
        AiPeriodKind.month => InsightsRange.month(today),
        AiPeriodKind.threeMonths => InsightsRange.threeMonths(today),
        _ => throw ArgumentError('$kind is a single day.'),
      };

  Future<AiRequest> build({
    required String question,
    required AiRoutePlan plan,
    required DateTime today,
  }) async {
    final t = dateOnly(today);
    final period = resolvePeriod(plan.period, t, assumed: plan.periodAssumed);
    final topics = plan.expandedTopics;
    final names = !plan.isSummary;

    // Everything except nutrition comes from the Insights data.
    final needsInsights = topics.any((x) => x != AiTopic.nutrition);
    InsightsRawData? raw;
    InsightsReport? report;
    if (needsInsights) {
      if (plan.period.isDay) {
        raw = await _insights.load(period.current);
      } else {
        final range = _rangeFor(plan.period, t);
        raw = await _insights.load(range.span);
        report = InsightsEngine.build(data: raw, range: range, today: t);
      }
    }

    final sections = <AiContextSection>[];
    for (final topic in topics) {
      sections.add(switch (topic) {
        AiTopic.nutrition => await _nutritionSection(
          period,
          t,
          plan.nutrients.isEmpty
              ? const {NutrientKind.calories}
              : plan.nutrients,
        ),
        _ =>
          plan.period.isDay
              ? _daySection(topic, raw!, period.current.from, t, names)
              : _periodSection(topic, raw!, report!, period, t, names),
      });
    }

    return AiRequest(
      question: question,
      topics: plan.topics,
      today: t,
      context: AiContext(
        period: period,
        sections: sections,
        categories: _categories(sections, plan, names),
      ),
    );
  }

  // -- Period sections -------------------------------------------------------

  AiContextSection _periodSection(
    AiTopic topic,
    InsightsRawData raw,
    InsightsReport report,
    AiPeriod period,
    DateTime today,
    bool includeNames,
  ) {
    switch (topic) {
      case AiTopic.sleep:
        return _metric(
          topic,
          report.sleep,
          period,
          valueKey: 'averageMinutesPerNight',
          daysKey: 'nightsRecorded',
          none: 'No sleep was recorded in this period.',
        );
      case AiTopic.steps:
        return _metric(
          topic,
          report.steps,
          period,
          valueKey: 'averageStepsPerDay',
          daysKey: 'daysRecorded',
          none: 'No step counts were recorded in this period.',
          extra: 'Today is left out because the day is not over.',
          round: 0,
        );
      case AiTopic.screenTime:
        return _metric(
          topic,
          report.screenTime,
          period,
          valueKey: 'averageMinutesPerDay',
          daysKey: 'daysRecorded',
          none: 'No screen time was stored for this period.',
          extra: 'Today is left out because the day is not over.',
          extraData: {
            if (raw.screenTimeDailyTargetMinutes != null)
              'dailyTargetMinutes': raw.screenTimeDailyTargetMinutes,
          },
        );
      case AiTopic.reading:
        return _metric(
          topic,
          report.reading,
          period,
          valueKey: 'averagePagesPerDay',
          daysKey: 'daysWithReading',
          none:
              'No reading sessions were logged in this period. That can mean '
              'you did not read, or did not log it.',
          extraData: {
            'periodDays': period.current.days,
            if (raw.readingDailyGoal != null)
              'dailyGoalPages': raw.readingDailyGoal,
          },
        );
      case AiTopic.habits:
        return _habitsPeriod(raw, report, period, today, includeNames);
      case AiTopic.weight:
        return _weightPeriod(raw, report.weight, period);
      case AiTopic.nutrition:
        throw StateError('Nutrition is built from meals.');
      case AiTopic.summary:
        throw StateError('A summary is expanded before building.');
    }
  }

  /// A metric report as a section. Averages need at least
  /// [minDaysForAverage] days, as on the Insights page.
  AiContextSection _metric(
    AiTopic topic,
    MetricReport m,
    AiPeriod period, {
    required String valueKey,
    required String daysKey,
    required String none,
    String? extra,
    Map<String, Object?> extraData = const {},
    int round = 1,
  }) {
    if (m.currentDays == 0) {
      return AiContextSection(
        key: topic.name,
        status: AiDataStatus.missing,
        note: none,
        data: extraData,
      );
    }
    final notes = <String>[?extra, ?m.note];
    final data = <String, Object?>{daysKey: m.currentDays, ...extraData};
    var status = AiDataStatus.ok;

    final current = m.current;
    if (current == null) {
      status = AiDataStatus.partial;
      notes.add(
        'Only ${m.currentDays} day(s) of data, and at least $minDaysForAverage '
        'are needed for an average.',
      );
    } else {
      data[valueKey] = _round(current.value, round);
      final previous = m.previous;
      final c = m.comparison;
      if (previous != null && c != null) {
        data['previousAverage'] = _round(previous.value, round);
        data['change'] = _round(c.delta, round);
        if (c.relative != null) {
          data['changePercent'] = _round(c.relative! * 100, 0);
        }
        data['trend'] = c.verdict.name;
      } else {
        status = AiDataStatus.partial;
        notes.add(
          'No comparison with the previous period: it has ${m.previousDays} '
          'day(s) of data and at least $minDaysForAverage are needed.',
        );
      }
    }
    return AiContextSection(
      key: topic.name,
      status: status,
      note: notes.isEmpty ? null : notes.join(' '),
      data: data,
    );
  }

  AiContextSection _habitsPeriod(
    InsightsRawData raw,
    InsightsReport report,
    AiPeriod period,
    DateTime today,
    bool includeNames,
  ) {
    if (raw.habits.isEmpty) {
      return const AiContextSection(
        key: 'habits',
        status: AiDataStatus.missing,
        note: 'No habits are set up.',
      );
    }
    final base = _metric(
      AiTopic.habits,
      report.habits,
      period,
      valueKey: 'completionPercent',
      daysKey: 'daysWithScheduledHabits',
      none: 'No habits were scheduled in this period.',
      round: 0,
    );
    if (!includeNames || base.status == AiDataStatus.missing) return base;

    final to = period.current.to.isAfter(today) ? today : period.current.to;
    final rows = <Map<String, Object?>>[];
    for (final h in raw.habits) {
      final s = calculateHabitStatsInWindow(
        habit: h,
        completions: raw.habitCompletions[h.id] ?? const {},
        from: period.current.from,
        to: to,
      );
      if (s.scheduledDays == 0) continue;
      rows.add({
        'name': h.name,
        'scheduledDays': s.scheduledDays,
        'completedDays': s.completedDays,
        'missedDays': s.missedDays.length,
      });
    }
    rows.sort(
      (a, b) => (b['missedDays']! as int).compareTo(a['missedDays']! as int),
    );
    return AiContextSection(
      key: 'habits',
      status: base.status,
      note: base.note,
      data: {
        ...base.data,
        'habitCount': rows.length,
        'mostMissed': rows.take(maxHabitsListed).toList(),
      },
    );
  }

  AiContextSection _weightPeriod(
    InsightsRawData raw,
    WeightReport w,
    AiPeriod period,
  ) {
    final unit = raw.weightUnit.label;
    if (w.entries == 0) {
      return const AiContextSection(
        key: 'weight',
        status: AiDataStatus.missing,
        note: 'No weight was recorded in this period.',
      );
    }
    if (!w.enough) {
      final inPeriod = [
        for (final v in raw.weight)
          if (period.current.contains(v.day)) v,
      ]..sort((a, b) => a.day.compareTo(b.day));
      return AiContextSection(
        key: 'weight',
        status: AiDataStatus.partial,
        note:
            'Only ${w.entries} weight entry in this period. At least '
            '$minWeightEntries are needed to describe a change.',
        data: {
          'unit': unit,
          'entries': w.entries,
          'latest': _round(inPeriod.last.value, 1),
        },
      );
    }
    return AiContextSection(
      key: 'weight',
      status: AiDataStatus.ok,
      data: {
        'unit': unit,
        'entries': w.entries,
        'first': _round(w.first!, 1),
        'latest': _round(w.last!, 1),
        'change': _round(w.change!, 1),
      },
    );
  }

  // -- Single-day sections ---------------------------------------------------

  AiContextSection _daySection(
    AiTopic topic,
    InsightsRawData raw,
    DateTime day,
    DateTime today,
    bool includeNames,
  ) {
    final isToday = day == today;
    const todayNote = 'Today is not over, so this may still change.';

    double? valueOf(List<DayValue> values) {
      for (final v in values) {
        if (dateOnly(v.day) == day) return v.value;
      }
      return null;
    }

    AiContextSection single(
      List<DayValue> values, {
      required String key,
      required String none,
      bool incompleteToday = false,
      int round = 1,
    }) {
      final v = valueOf(values);
      if (v == null) {
        return AiContextSection(
          key: topic.name,
          status: AiDataStatus.missing,
          note: none,
        );
      }
      final partial = incompleteToday && isToday;
      return AiContextSection(
        key: topic.name,
        status: partial ? AiDataStatus.partial : AiDataStatus.ok,
        note: partial ? todayNote : null,
        data: {key: _round(v, round)},
      );
    }

    switch (topic) {
      case AiTopic.sleep:
        return single(
          raw.sleepMinutes,
          key: 'sleepMinutes',
          none: 'No sleep was recorded for this day.',
          round: 0,
        );
      case AiTopic.steps:
        return single(
          raw.steps,
          key: 'steps',
          none: 'No step count was recorded for this day.',
          incompleteToday: true,
          round: 0,
        );
      case AiTopic.screenTime:
        return single(
          raw.screenTimeMinutes,
          key: 'screenMinutes',
          none: 'No screen time was stored for this day.',
          incompleteToday: true,
          round: 0,
        );
      case AiTopic.weight:
        final s = single(
          raw.weight,
          key: 'weight',
          none: 'No weight was recorded for this day.',
        );
        return s.status == AiDataStatus.missing
            ? s
            : AiContextSection(
                key: s.key,
                status: s.status,
                note: s.note,
                data: {...s.data, 'unit': raw.weightUnit.label},
              );
      case AiTopic.reading:
        for (final r in raw.reading) {
          if (dateOnly(r.day) == day) {
            return AiContextSection(
              key: 'reading',
              status: AiDataStatus.ok,
              data: {
                'pages': r.pages,
                'sessions': r.sessions,
                if (r.minutes != null) 'minutes': r.minutes,
              },
            );
          }
        }
        return const AiContextSection(
          key: 'reading',
          status: AiDataStatus.missing,
          note:
              'No reading session was logged for this day. That can mean you '
              'did not read, or did not log it.',
        );
      case AiTopic.habits:
        return _habitsDay(raw, day, includeNames, isToday);
      case AiTopic.nutrition:
        throw StateError('Nutrition is built from meals.');
      case AiTopic.summary:
        throw StateError('A summary is expanded before building.');
    }
  }

  AiContextSection _habitsDay(
    InsightsRawData raw,
    DateTime day,
    bool includeNames,
    bool isToday,
  ) {
    final counts = habitDayCounts(
      habits: raw.habits,
      completions: raw.habitCompletions,
      from: day,
      to: day,
    );
    if (counts.isEmpty) {
      return const AiContextSection(
        key: 'habits',
        status: AiDataStatus.missing,
        note: 'No habits were scheduled for this day.',
      );
    }
    final c = counts.first;
    return AiContextSection(
      key: 'habits',
      status: isToday ? AiDataStatus.partial : AiDataStatus.ok,
      note: isToday
          ? 'Today is not over, so habits may still be completed.'
          : null,
      data: {
        'scheduled': c.scheduled,
        'completed': c.completed,
        if (includeNames)
          'habits': [
            for (final h in raw.habits)
              if (isScheduled(h, day))
                {
                  'name': h.name,
                  'completed': (raw.habitCompletions[h.id] ?? const {}).any(
                    (d) => dateOnly(d) == day,
                  ),
                },
          ],
      },
    );
  }

  // -- Nutrition -------------------------------------------------------------

  Future<AiContextSection> _nutritionSection(
    AiPeriod period,
    DateTime today,
    Set<NutrientKind> kinds,
  ) async {
    final entries = await _nutrition
        .watchEntries(from: period.current.from, to: period.current.to)
        .first;
    final isDay = period.kind.isDay;
    final day = period.current.from;

    // Today's partial total would pull a multi-day average down.
    final counted = [
      for (final e in entries)
        if (isDay || dateOnly(e.loggedAt) != today) e,
    ];
    final ordered = NutrientKind.values.where(kinds.contains).toList();

    if (counted.isEmpty) {
      return AiContextSection(
        key: 'nutrition',
        status: AiDataStatus.missing,
        note: isDay
            ? 'No meals were logged for this day. That means nothing was '
                  'logged, not that nothing was eaten.'
            : 'No meals were logged in this period (today is left out because '
                  'it is not over). That means nothing was logged, not that '
                  'nothing was eaten.',
      );
    }

    final totals = NutrientTotals.of([for (final e in counted) e.nutrients]);
    final gaps = [
      for (final k in ordered)
        if (totals.missingOf(k) > 0) k,
    ];
    final notes = <String>[
      if (isDay && day == today)
        'Today is not over, so these totals may still change.',
      if (gaps.isNotEmpty)
        '${[for (final k in gaps) '${totals.missingOf(k)} entries had no '
                  '${k.label.toLowerCase()} value'].join(', ')}, so the figures '
            'may be lower than what was eaten.',
    ];

    final Map<String, Object?> data;
    if (isDay) {
      data = {
        'mealsLogged': counted.length,
        'total': {
          for (final k in ordered)
            _nutrientKey(k): _round(totals.valueOf(k), 0),
        },
      };
    } else {
      final byDay = <DateTime, List<MealEntry>>{};
      for (final e in counted) {
        byDay.putIfAbsent(dateOnly(e.loggedAt), () => []).add(e);
      }
      final avg = <String, Object?>{};
      for (final k in ordered) {
        final sums = [
          for (final list in byDay.values)
            NutrientTotals.of([for (final e in list) e.nutrients]).valueOf(k),
        ];
        avg[_nutrientKey(k)] = _round(
          sums.reduce((a, b) => a + b) / sums.length,
          0,
        );
      }
      data = {
        'daysWithMeals': byDay.length,
        'periodDays': period.current.days,
        'averagePerLoggedDay': avg,
      };
    }

    if (kinds.contains(NutrientKind.calories)) {
      final summary = await _nutrition
          .watchDailySummary(period.current.to)
          .first;
      if (summary.hasTarget) {
        data['calorieTarget'] = _round(summary.targetCalories!, 0);
      }
    }

    return AiContextSection(
      key: 'nutrition',
      status: notes.isEmpty ? AiDataStatus.ok : AiDataStatus.partial,
      note: notes.isEmpty ? null : notes.join(' '),
      data: data,
    );
  }

  static String _nutrientKey(NutrientKind k) => switch (k) {
    NutrientKind.calories => 'caloriesKcal',
    NutrientKind.protein => 'proteinG',
    NutrientKind.carbs => 'carbsG',
    NutrientKind.fat => 'fatG',
    NutrientKind.fibre => 'fibreG',
  };

  // -- Preview text ----------------------------------------------------------

  /// What the user is told is being sent. Derived from the sections, so a
  /// missing section is listed as having no data rather than as sent.
  static List<String> _categories(
    List<AiContextSection> sections,
    AiRoutePlan plan,
    bool names,
  ) {
    final out = <String>['Your question, exactly as typed'];
    for (final s in sections) {
      final topic = AiTopic.values.firstWhere((t) => t.name == s.key);
      if (s.status == AiDataStatus.missing) {
        out.add('${topic.label}: no data found, only a note saying so');
        continue;
      }
      var line = '${topic.label}: ${topic.description.toLowerCase()}';
      if (topic == AiTopic.habits && names) {
        line += ' (includes the names of your habits)';
      }
      if (topic == AiTopic.nutrition) {
        final kinds = [
          for (final k in NutrientKind.values)
            if ((plan.nutrients.isEmpty
                    ? const {NutrientKind.calories}
                    : plan.nutrients)
                .contains(k))
              k.label.toLowerCase(),
        ];
        line = 'Nutrition: ${kinds.join(', ')} totals only, no food names';
      }
      out.add(line);
    }
    out.add('The date range and today\'s date');
    return out;
  }

  static num _round(double v, int digits) =>
      digits == 0 ? v.round() : double.parse(v.toStringAsFixed(digits));
}
