import 'dart:convert';

import '../../core/utils/date_utils.dart';
import 'insights_range.dart';
import 'nutrients.dart';

// -- Versions and limits -----------------------------------------------------

/// Version of the consent text. Raise it whenever what is sent, or where it
/// is sent, changes. Consent given for an older version no longer counts, so
/// the user is asked again.
const aiConsentVersion = 2;

/// Version of the request and response JSON. See the README for the contract.
const aiSchemaVersion = 1;

/// Longest question accepted, in characters.
const aiMaxQuestionLength = 400;

/// Longest reply text kept from a provider, per field.
const aiMaxReplyFieldLength = 1200;

/// Most items kept in each reply list.
const aiMaxReplyItems = 8;

// -- Topics and periods ------------------------------------------------------

/// What a question is about. Each topic maps to the least data that can answer
/// it.
enum AiTopic {
  weight('Weight', 'Weight and change over the period'),
  sleep('Sleep', 'Average sleep and change'),
  steps('Steps', 'Average daily steps and change'),
  reading('Reading', 'Days read, pages per day and change'),
  habits('Habits', 'Completion rate and the habits you miss most'),
  nutrition('Nutrition', 'Calories and the nutrients you asked about'),
  screenTime('Screen time', 'Total daily phone time and change'),
  summary('Weekly summary', 'A short overview of each area, without names');

  const AiTopic(this.label, this.description);
  final String label;
  final String description;

  /// The areas a [summary] covers. Never includes free-text names.
  static const summaryParts = [
    habits,
    reading,
    sleep,
    steps,
    nutrition,
    screenTime,
    weight,
  ];
}

/// The ranges a question can use. Anything else is clarified with the user.
enum AiPeriodKind {
  today('Today'),
  yesterday('Yesterday'),
  week('Last 7 days'),
  month('This month'),
  threeMonths('Last 3 months');

  const AiPeriodKind(this.label);
  final String label;

  bool get isDay => this == today || this == yesterday;
}

/// A period resolved to dates.
class AiPeriod {
  const AiPeriod({
    required this.kind,
    required this.current,
    this.previous,
    this.assumed = false,
  });

  final AiPeriodKind kind;
  final DatePeriod current;

  /// The period used for comparison. Null for single days.
  final DatePeriod? previous;

  /// True when the question named no period and the default was used.
  final bool assumed;

  Map<String, Object?> toJson() => {
    'label': kind.label,
    'from': dayKey(current.from),
    'to': dayKey(current.to),
    'days': current.days,
    if (previous != null) 'comparedFrom': dayKey(previous!.from),
    if (previous != null) 'comparedTo': dayKey(previous!.to),
  };
}

// -- Routing -----------------------------------------------------------------

sealed class AiRouteResult {
  const AiRouteResult();
}

/// A question the router understood.
class AiRoutePlan extends AiRouteResult {
  const AiRoutePlan({
    required this.topics,
    required this.period,
    required this.periodAssumed,
    this.nutrients = const {},
  });

  final List<AiTopic> topics;
  final AiPeriodKind period;
  final bool periodAssumed;

  /// Which nutrients to send when [topics] includes nutrition.
  final Set<NutrientKind> nutrients;

  /// [topics] with a summary replaced by its parts.
  List<AiTopic> get expandedTopics => [
    for (final t in topics)
      if (t == AiTopic.summary) ...AiTopic.summaryParts else t,
  ];

  bool get isSummary => topics.contains(AiTopic.summary);
}

/// A question the router could not place with confidence. Nothing is sent.
class AiRouteClarify extends AiRouteResult {
  const AiRouteClarify({
    required this.message,
    this.topicOptions = const [],
    this.periodOptions = const [],
  });

  final String message;
  final List<AiTopic> topicOptions;
  final List<AiPeriodKind> periodOptions;
}

// -- Context -----------------------------------------------------------------

enum AiDataStatus { ok, partial, missing }

/// The figures for one topic, with an honest statement of what is missing.
class AiContextSection {
  const AiContextSection({
    required this.key,
    required this.status,
    this.note,
    this.data = const {},
  });

  /// Stable name in the payload, for example `sleep`.
  final String key;
  final AiDataStatus status;

  /// Why the data is missing or incomplete, in plain language.
  final String? note;
  final Map<String, Object?> data;

  Map<String, Object?> toJson() => {
    'status': status.name,
    if (note != null) 'note': note,
    'data': data,
  };
}

class AiContext {
  const AiContext({
    required this.period,
    required this.sections,
    required this.categories,
  });

  final AiPeriod period;
  final List<AiContextSection> sections;

  /// Plain-language list of what the payload holds, for the consent preview.
  /// Built from the sections themselves, so it matches what is sent.
  final List<String> categories;

  /// Notes about missing or partial data. Shown to the user by the app itself,
  /// so they never depend on the provider repeating them.
  List<String> get dataNotes => [
    for (final s in sections)
      if (s.note != null) '${_titleOf(s.key)}: ${s.note}',
  ];

  static String _titleOf(String key) {
    for (final t in AiTopic.values) {
      if (t.name == key) return t.label;
    }
    return key;
  }
}

// -- Request and reply -------------------------------------------------------

/// Instructions placed in every request so they are visible in the preview.
/// A backend should also enforce its own rules and not rely on these alone.
const aiRules = [
  'Answer only from the figures in "context". Never invent numbers.',
  'If a section is missing or partial, say what is missing.',
  'Keep facts, suggestions and data limitations in separate fields.',
  'Do not give medical diagnoses or treatment advice.',
  'Do not claim to have changed any data or taken any action.',
  'Keep the reply short.',
];

/// The one thing sent to a provider. [toJson] is the exact payload, and the
/// preview shows the same text, so the user sees what leaves the device.
class AiRequest {
  const AiRequest({
    required this.question,
    required this.topics,
    required this.context,
    required this.today,
  });

  final String question;
  final List<AiTopic> topics;
  final AiContext context;
  final DateTime today;

  Map<String, Object?> toJson() => {
    'schemaVersion': aiSchemaVersion,
    'question': question,
    'today': dayKey(today),
    'topics': [for (final t in topics) t.name],
    'period': context.period.toJson(),
    'context': {for (final s in context.sections) s.key: s.toJson()},
    'rules': aiRules,
  };

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());
}

/// A provider's answer, in separate fields so the app can show facts apart
/// from suggestions.
class AiReply {
  const AiReply({
    required this.summary,
    this.facts = const [],
    this.suggestions = const [],
    this.limitations = const [],
  });

  final String summary;
  final List<String> facts;
  final List<String> suggestions;
  final List<String> limitations;

  /// Reads and validates a decoded response body. Throws [FormatException]
  /// when it does not match the contract. Text is trimmed and capped.
  factory AiReply.fromJson(Object? json) {
    if (json is! Map) throw const FormatException('Reply is not an object.');
    final summary = json['summary'];
    if (summary is! String || summary.trim().isEmpty) {
      throw const FormatException('Reply has no summary.');
    }
    List<String> list(String key) {
      final v = json[key];
      if (v == null) return const [];
      if (v is! List) throw FormatException('"$key" is not a list.');
      return [
        for (final item in v)
          if (item is String && item.trim().isNotEmpty) _cap(item),
      ].take(aiMaxReplyItems).toList();
    }

    return AiReply(
      summary: _cap(summary),
      facts: list('facts'),
      suggestions: list('suggestions'),
      limitations: list('limitations'),
    );
  }

  static String _cap(String s) {
    final t = s.trim();
    return t.length <= aiMaxReplyFieldLength
        ? t
        : '${t.substring(0, aiMaxReplyFieldLength)}...';
  }

  Map<String, Object?> toJson() => {
    'summary': summary,
    'facts': facts,
    'suggestions': suggestions,
    'limitations': limitations,
  };
}

// -- Failures ----------------------------------------------------------------

enum AiFailureKind {
  /// AI is switched off in Settings.
  disabled,

  /// External requests need consent that has not been given.
  consentRequired,

  /// No backend is configured in this build.
  notConfigured,

  /// The selected provider does not exist in this build.
  unavailable,
  offline,
  timeout,
  unauthorized,
  rateLimited,

  /// The model is not offered to this project on the free tier.
  modelUnavailable,
  badRequest,
  server,

  /// The response did not match the contract.
  badResponse,
  unknown,
}

class AiFailure implements Exception {
  const AiFailure(this.kind, {this.detail, this.retryAfter});

  final AiFailureKind kind;

  /// Short technical detail for support, never the payload or a secret.
  final String? detail;

  /// From the server's Retry-After header, when it sent one.
  final Duration? retryAfter;

  /// Whether trying the same request again can help.
  bool get canRetry => switch (kind) {
    AiFailureKind.offline ||
    AiFailureKind.timeout ||
    AiFailureKind.rateLimited ||
    AiFailureKind.server ||
    AiFailureKind.unknown => true,
    _ => false,
  };

  String get message => switch (kind) {
    AiFailureKind.disabled => 'AI Assistant is turned off.',
    AiFailureKind.consentRequired =>
      'Allow external AI requests first to use this provider.',
    AiFailureKind.notConfigured =>
      'No AI backend is set up in this version of the app.',
    AiFailureKind.unavailable => 'This AI provider is not available.',
    AiFailureKind.offline =>
      "Couldn't connect. Check your internet connection.",
    AiFailureKind.timeout => 'The AI service took too long to answer.',
    AiFailureKind.unauthorized =>
      'The AI service did not accept the API key or access for this app. '
          'Nothing was answered.',
    AiFailureKind.rateLimited =>
      retryAfter == null
          ? 'Usage limit reached or too many requests. Try again later.'
          : 'Usage limit reached or too many requests. Try again in '
                '${_wait(retryAfter!)}.',
    AiFailureKind.modelUnavailable =>
      'The model was not found or is not available on the free tier for this '
          'project. The app does not switch to another model.',
    AiFailureKind.badRequest => 'The AI service could not use this request.',
    AiFailureKind.server => 'The AI service had a problem. Try again later.',
    AiFailureKind.badResponse =>
      'The AI service sent an answer the app could not read.',
    AiFailureKind.unknown => 'Something went wrong with the AI request.',
  };

  static String _wait(Duration d) =>
      d.inMinutes >= 1 ? '${d.inMinutes} min' : '${d.inSeconds.clamp(1, 59)} s';

  @override
  String toString() =>
      'AiFailure(${kind.name}${detail == null ? '' : ': $detail'})';
}

// -- Settings and chat -------------------------------------------------------

class AiSettings {
  const AiSettings({
    this.enabled = false,
    this.consentVersion,
    this.reviewBeforeSend = true,
    this.providerId,
  });

  /// Off until the user turns it on.
  final bool enabled;

  /// The consent version for external requests, or null when not given.
  final int? consentVersion;

  /// Show the exact payload and ask before every external request.
  final bool reviewBeforeSend;

  /// The provider the user chose, or null for the default.
  final String? providerId;

  bool get hasExternalConsent => consentVersion == aiConsentVersion;

  AiSettings copyWith({
    bool? enabled,
    int? consentVersion,
    bool? reviewBeforeSend,
    String? providerId,
  }) => AiSettings(
    enabled: enabled ?? this.enabled,
    consentVersion: consentVersion ?? this.consentVersion,
    reviewBeforeSend: reviewBeforeSend ?? this.reviewBeforeSend,
    providerId: providerId ?? this.providerId,
  );
}

enum AiRole {
  user,
  assistant;

  static AiRole fromName(String? name) =>
      AiRole.values.firstWhere((r) => r.name == name, orElse: () => user);
}

class AiConversation {
  const AiConversation({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;
}

/// What the app stores for an assistant reply, besides the reply itself.
class AiMessageDetails {
  const AiMessageDetails({
    this.reply,
    this.dataNotes = const [],
    this.periodLabel,
    this.periodAssumed = false,
  });

  final AiReply? reply;

  /// Notes the app wrote itself about missing or partial data.
  final List<String> dataNotes;
  final String? periodLabel;
  final bool periodAssumed;

  String encode() => jsonEncode({
    if (reply != null) 'reply': reply!.toJson(),
    'dataNotes': dataNotes,
    if (periodLabel != null) 'periodLabel': periodLabel,
    'periodAssumed': periodAssumed,
  });

  /// Tolerates damaged or missing JSON by returning empty details.
  static AiMessageDetails decode(String? source) {
    if (source == null || source.isEmpty) return const AiMessageDetails();
    try {
      final json = jsonDecode(source);
      if (json is! Map) return const AiMessageDetails();
      AiReply? reply;
      if (json['reply'] != null) {
        reply = AiReply.fromJson(json['reply']);
      }
      final notes = json['dataNotes'];
      return AiMessageDetails(
        reply: reply,
        dataNotes: notes is List ? [for (final n in notes) '$n'] : const [],
        periodLabel: json['periodLabel'] as String?,
        periodAssumed: json['periodAssumed'] == true,
      );
    } on FormatException {
      return const AiMessageDetails();
    }
  }
}

class AiChatMessage {
  const AiChatMessage({
    required this.id,
    required this.conversationId,
    required this.role,
    required this.body,
    required this.createdAt,
    this.providerId,
    this.details = const AiMessageDetails(),
    this.payload,
  });

  final int id;
  final int conversationId;
  final AiRole role;

  /// The question, or the reply summary.
  final String body;
  final DateTime createdAt;
  final String? providerId;
  final AiMessageDetails details;

  /// For a question: the exact request payload, as sent or as it would have
  /// been sent. Kept so "Data sent" can be shown again.
  final String? payload;

  bool get isMock => providerId == 'mock';
}
