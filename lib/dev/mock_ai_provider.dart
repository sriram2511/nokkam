import 'package:flutter/foundation.dart';

import '../core/utils/date_utils.dart';
import '../domain/models/ai.dart';
import '../domain/services/ai_provider.dart';

/// DEVELOPMENT ONLY. Answers from the figures in the request, entirely on this
/// device. It never uses the network, so it needs no consent.
///
/// It is created only when [kDebugMode] is true (see `aiProviderRegistry`),
/// and the constructor refuses to run otherwise, so it cannot be registered
/// or selected in a release build.
class MockAiProvider implements AiProvider {
  MockAiProvider({this.delay = const Duration(milliseconds: 500)}) {
    if (!kDebugMode) {
      throw StateError('MockAiProvider exists in debug builds only.');
    }
  }

  final Duration delay;

  @override
  String get id => mockAiProviderId;

  @override
  String get displayName => 'Mock (development)';

  @override
  bool get isExternal => false;

  @override
  bool get isConfigured => kDebugMode;

  @override
  Future<AiReply> send(AiRequest request) async {
    await Future<void>.delayed(delay);

    final facts = <String>[];
    final suggestions = <String>[];
    final limitations = <String>[];

    for (final s in request.context.sections) {
      final label = _label(s.key);
      if (s.status == AiDataStatus.missing) {
        limitations.add('$label: ${s.note ?? 'no data found.'}');
        continue;
      }
      facts.addAll(_facts(s));
      if (s.note != null) limitations.add('$label: ${s.note}');
      suggestions.addAll(_suggestions(s));
    }

    final period = request.context.period;
    final shown = facts.isEmpty
        ? 'I found no stored data to answer this for ${period.kind.label.toLowerCase()}.'
        : 'Here is what your stored data shows for '
              '${period.kind.label.toLowerCase()} '
              '(${formatShortDate(period.current.from)}'
              '${period.current.days > 1 ? ' to ${formatShortDate(period.current.to)}' : ''}).';

    return AiReply(
      summary: shown,
      facts: facts,
      suggestions: suggestions,
      limitations: limitations,
    );
  }

  static String _label(String key) {
    for (final t in AiTopic.values) {
      if (t.name == key) return t.label;
    }
    return key;
  }

  static String _minutes(Object? v) =>
      formatDuration(Duration(minutes: (v as num).round()));

  static String _num(Object? v) => formatInt(v as num);

  /// Plain sentences built only from values present in the section.
  static List<String> _facts(AiContextSection s) {
    final d = s.data;
    final out = <String>[];

    String? change(String Function(Object?) fmt) {
      if (d['change'] == null) return null;
      final c = d['change']! as num;
      final dir = c == 0 ? 'unchanged' : (c > 0 ? 'up' : 'down');
      return c == 0
          ? 'unchanged from the previous period'
          : '$dir ${fmt(c.abs())} from the previous period';
    }

    switch (s.key) {
      case 'sleep':
        if (d['averageMinutesPerNight'] != null) {
          out.add(
            'Average sleep was ${_minutes(d['averageMinutesPerNight'])} a '
            'night over ${d['nightsRecorded']} recorded night(s)'
            '${_tail(change(_minutes))}.',
          );
        } else if (d['sleepMinutes'] != null) {
          out.add('You slept ${_minutes(d['sleepMinutes'])}.');
        } else if (d['nightsRecorded'] != null) {
          out.add('Sleep was recorded on ${d['nightsRecorded']} night(s).');
        }
      case 'steps':
        if (d['averageStepsPerDay'] != null) {
          out.add(
            'You averaged ${_num(d['averageStepsPerDay'])} steps a day over '
            '${d['daysRecorded']} day(s)${_tail(change(_num))}.',
          );
        } else if (d['steps'] != null) {
          out.add('You took ${_num(d['steps'])} steps.');
        }
      case 'screenTime':
        if (d['averageMinutesPerDay'] != null) {
          out.add(
            'Screen time averaged ${_minutes(d['averageMinutesPerDay'])} a day'
            '${_tail(change(_minutes))}.',
          );
        } else if (d['screenMinutes'] != null) {
          out.add('Screen time was ${_minutes(d['screenMinutes'])}.');
        }
      case 'reading':
        if (d['daysWithReading'] != null) {
          out.add(
            'You logged reading on ${d['daysWithReading']} of '
            '${d['periodDays']} days.',
          );
        }
        if (d['averagePagesPerDay'] != null) {
          out.add(
            'That is about ${d['averagePagesPerDay']} pages a day'
            '${_tail(change((v) => '$v'))}.',
          );
        }
        if (d['pages'] != null) {
          out.add(
            'You read ${d['pages']} pages in ${d['sessions']} session(s).',
          );
        }
      case 'habits':
        if (d['completionPercent'] != null) {
          out.add(
            'You completed ${d['completionPercent']}% of scheduled habits'
            '${_tail(change((v) => '$v points'))}.',
          );
        }
        if (d['scheduled'] != null) {
          out.add(
            'You completed ${d['completed']} of ${d['scheduled']} scheduled '
            'habits.',
          );
        }
        final missed = d['mostMissed'];
        if (missed is List && missed.isNotEmpty) {
          for (final h in missed.take(3)) {
            final m = h as Map;
            out.add(
              '"${m['name']}": missed ${m['missedDays']} of '
              '${m['scheduledDays']} scheduled days.',
            );
          }
        }
      case 'weight':
        final unit = d['unit'] ?? '';
        if (d['change'] != null) {
          out.add(
            'Weight went from ${d['first']} $unit to ${d['latest']} $unit '
            '(${(d['change']! as num) >= 0 ? '+' : ''}${d['change']} $unit) '
            'across ${d['entries']} entries.',
          );
        } else if (d['latest'] != null) {
          out.add(
            'Your latest weight in this period was ${d['latest']} $unit.',
          );
        } else if (d['weight'] != null) {
          out.add('Weight was ${d['weight']} $unit.');
        }
      case 'nutrition':
        final nutrients = d['total'] ?? d['averagePerLoggedDay'];
        final label = d['total'] != null
            ? 'You logged'
            : 'On days with meals you averaged';
        if (nutrients is Map && nutrients.isNotEmpty) {
          out.add(
            '$label ${nutrients.entries.map((e) => _nutrient(e.key as String, e.value)).join(', ')}'
            '${d['mealsLogged'] != null ? ' across ${d['mealsLogged']} meal(s)' : ''}.',
          );
        }
        if (d['daysWithMeals'] != null) {
          out.add(
            'Meals were logged on ${d['daysWithMeals']} of '
            '${d['periodDays']} days.',
          );
        }
        if (d['calorieTarget'] != null) {
          out.add('Your calorie target is ${_num(d['calorieTarget'])} kcal.');
        }
    }
    return out;
  }

  static String _tail(String? s) => s == null ? '' : ', $s';

  static String _nutrient(String key, Object? v) => switch (key) {
    'caloriesKcal' => '${_num(v)} kcal',
    'proteinG' => '${_num(v)} g protein',
    'carbsG' => '${_num(v)} g carbs',
    'fatG' => '${_num(v)} g fat',
    'fibreG' => '${_num(v)} g fibre',
    _ => '$key $v',
  };

  /// Gentle, non-medical ideas tied to what the data shows.
  static List<String> _suggestions(AiContextSection s) {
    final d = s.data;
    switch (s.key) {
      case 'habits':
        final missed = d['mostMissed'];
        if (missed is List && missed.isNotEmpty) {
          final top = missed.first as Map;
          if ((top['missedDays'] as int? ?? 0) > 0) {
            return [
              'You could check whether the schedule for "${top['name']}" '
                  'suits your week, or attach it to something you already do.',
            ];
          }
        }
      case 'reading':
        if (d['daysWithReading'] is int && (d['daysWithReading'] as int) < 3) {
          return ['A short, fixed reading slot may make logging easier.'];
        }
      case 'sleep' || 'steps' || 'weight' || 'screenTime' || 'nutrition':
        if (s.status == AiDataStatus.partial &&
            (s.note ?? '').contains('needed')) {
          return [
            'Logging on a few more days will make this answer more reliable.',
          ];
        }
    }
    return const [];
  }
}
