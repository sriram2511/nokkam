import '../models/ai.dart';
import '../models/nutrients.dart';

/// Decides, with fixed rules and no network, which topics and period a
/// question needs. When it is not sure, it asks the user instead of guessing,
/// so nothing broad is ever sent by default.
abstract final class AiQuestionRouter {
  /// [topic] and [period] are the user's own choices after a clarification.
  /// They replace what the rules would have found.
  static AiRouteResult route(
    String question, {
    AiTopic? topic,
    AiPeriodKind? period,
  }) {
    final text = _normalise(question);
    final tokens = text.isEmpty ? <String>[] : text.split(' ');

    // Topics.
    final List<AiTopic> topics;
    if (topic != null) {
      topics = [topic];
    } else {
      final found = _topicsIn(tokens, text);
      if (found.isEmpty) {
        return const AiRouteClarify(
          message:
              "I'm not sure which area you mean, so I haven't sent anything. "
              'Choose a topic.',
          topicOptions: _askable,
        );
      }
      if (found.length > 3) {
        return const AiRouteClarify(
          message:
              'That covers a lot of areas. Choose one to start with. '
              'Nothing was sent.',
          topicOptions: _askable,
        );
      }
      topics = found;
    }

    // Period.
    final AiPeriodKind kind;
    var assumed = false;
    if (period != null) {
      kind = period;
    } else {
      final result = _periodIn(tokens, text);
      if (result.unclear) {
        return const AiRouteClarify(
          message:
              'I can look at today, yesterday, the last 7 days, this month or '
              'the last 3 months. Choose one. Nothing was sent.',
          periodOptions: AiPeriodKind.values,
        );
      }
      kind = result.kind ?? AiPeriodKind.week;
      assumed = result.kind == null;
    }

    return AiRoutePlan(
      topics: topics,
      period: kind,
      periodAssumed: assumed,
      nutrients: topics.contains(AiTopic.nutrition)
          ? _nutrientsIn(tokens)
          : const {},
    );
  }

  static const _askable = [
    AiTopic.summary,
    AiTopic.weight,
    AiTopic.sleep,
    AiTopic.steps,
    AiTopic.reading,
    AiTopic.habits,
    AiTopic.nutrition,
    AiTopic.screenTime,
  ];

  static String _normalise(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  // Words that must match exactly, and word beginnings.
  static const _exact = <AiTopic, Set<String>>{
    AiTopic.weight: {'kg', 'lbs', 'lb', 'weight', 'weigh', 'weighed'},
    AiTopic.sleep: {'sleep', 'slept', 'sleeping', 'nap', 'naps'},
    AiTopic.steps: {'steps', 'step', 'walk', 'walked', 'walking'},
    AiTopic.reading: {'read', 'reading', 'book', 'books', 'pages', 'page'},
    AiTopic.habits: {'habit', 'habits', 'streak', 'streaks'},
    AiTopic.nutrition: {
      'protein',
      'proteins',
      'calorie',
      'calories',
      'kcal',
      'carb',
      'carbs',
      'carbohydrate',
      'carbohydrates',
      'fat',
      'fats',
      'fibre',
      'fiber',
      'nutrition',
      'eat',
      'ate',
      'eaten',
      'eating',
      'food',
      'meal',
      'meals',
      'diet',
      'macros',
    },
    AiTopic.screenTime: {'screen', 'screentime', 'phone', 'usage'},
  };

  static const _summaryWords = {
    'summarise',
    'summarize',
    'summary',
    'progress',
    'overview',
    'recap',
  };

  static List<AiTopic> _topicsIn(List<String> tokens, String text) {
    final set = tokens.toSet();
    final found = <AiTopic>[
      for (final entry in _exact.entries)
        if (entry.value.any(set.contains)) entry.key,
    ];
    if (found.isNotEmpty) return found;
    if (set.any(_summaryWords.contains) || text.contains('how am i doing')) {
      return [AiTopic.summary];
    }
    return const [];
  }

  static Set<NutrientKind> _nutrientsIn(List<String> tokens) {
    final set = tokens.toSet();
    final out = <NutrientKind>{
      if (set.any({'protein', 'proteins'}.contains)) NutrientKind.protein,
      if (set.any({'carb', 'carbs', 'carbohydrate', 'carbohydrates'}.contains))
        NutrientKind.carbs,
      if (set.any({'fat', 'fats'}.contains)) NutrientKind.fat,
      if (set.any({'fibre', 'fiber'}.contains)) NutrientKind.fibre,
      if (set.any({'calorie', 'calories', 'kcal'}.contains))
        NutrientKind.calories,
      if (set.contains('macros')) ...{
        NutrientKind.protein,
        NutrientKind.carbs,
        NutrientKind.fat,
      },
    };
    return out.isEmpty ? {NutrientKind.calories} : out;
  }

  // Phrases that name a period the app does not support. Checked first so
  // "last month" is never read as "this month".
  static const _unsupported = [
    'last week',
    'last month',
    'last year',
    'this year',
    'last night',
    'ago',
    'all time',
    'ever',
  ];

  static ({AiPeriodKind? kind, bool unclear}) _periodIn(
    List<String> tokens,
    String text,
  ) {
    final padded = ' $text ';
    for (final phrase in _unsupported) {
      if (padded.contains(' $phrase ')) return (kind: null, unclear: true);
    }
    final set = tokens.toSet();
    final found = <AiPeriodKind>{
      if (set.contains('today') || set.contains('tonight')) AiPeriodKind.today,
      if (set.contains('yesterday')) AiPeriodKind.yesterday,
      if (padded.contains(' 3 months ') ||
          padded.contains(' three months ') ||
          set.contains('quarter'))
        AiPeriodKind.threeMonths
      else if (set.contains('month') || padded.contains(' 30 days '))
        AiPeriodKind.month,
      if (set.contains('week') ||
          set.contains('weekly') ||
          padded.contains(' 7 days ') ||
          padded.contains(' seven days '))
        AiPeriodKind.week,
    };
    if (found.length > 1) return (kind: null, unclear: true);
    return (kind: found.isEmpty ? null : found.first, unclear: false);
  }
}
