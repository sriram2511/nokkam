import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../domain/models/ai.dart';
import '../../domain/services/ai_provider.dart';
import 'remote_ai_provider.dart';

/// The Gemini model used by default. It is a free-tier model in this app.
/// Change it here only. There is no automatic fallback to another model.
const geminiModelId = 'gemini-3.5-flash-lite';

/// Where the key and model come from. The key is read from the build, from
/// `GEMINI_API_KEY` (see `tool/build_with_gemini.ps1`). It is never in source.
class GeminiConfig {
  const GeminiConfig({this.apiKey = '', this.model = geminiModelId});

  factory GeminiConfig.fromEnvironment() =>
      const GeminiConfig(apiKey: String.fromEnvironment('GEMINI_API_KEY'));

  final String apiKey;
  final String model;

  static final _modelPattern = RegExp(r'^[a-z0-9][a-z0-9.\-]{0,63}$');

  /// True when a key was built in. The key itself is never shown.
  bool get hasKey => apiKey.isNotEmpty;

  /// True when the key is safe to send as a header value. Google issues keys
  /// in more than one format (legacy `AIza...` and newer `AQ.` auth keys), and
  /// the format and length can change, so this checks shape only: printable
  /// ASCII, no spaces, no quotes, and a loose upper bound.
  bool get hasValidKey => isWellFormedKey(apiKey);

  static bool isWellFormedKey(String value) =>
      value.isNotEmpty &&
      value.length <= 512 &&
      _keyChars.hasMatch(value) &&
      !value.contains('"') &&
      !value.contains("'");

  static final _keyChars = RegExp(r'^[\x21-\x7E]+$');

  bool get hasValidModel => _modelPattern.hasMatch(model);

  Uri get endpoint => Uri.parse(
    'https://generativelanguage.googleapis.com/v1beta/models/'
    '$model:generateContent',
  );
}

/// Calls the Gemini Developer API directly from the app, on the free tier.
///
/// - One attempt per call. Errors are shown and the user retries by hand.
/// - No model or provider fallback. An unavailable model stays unavailable.
/// - The key goes only in the `x-goog-api-key` header, never in the URL, a
///   log or an error message.
/// - The user message is the same JSON the "Data sent" preview shows.
class GeminiAiProvider implements AiProvider {
  GeminiAiProvider({required this.config, required this._transport});

  final GeminiConfig config;
  final AiTransport _transport;

  @override
  String get id => geminiAiProviderId;

  @override
  String get displayName => 'Gemini';

  @override
  bool get isExternal => true;

  @override
  bool get isConfigured =>
      config.hasKey && config.hasValidKey && config.hasValidModel;

  @override
  Future<AiReply> send(AiRequest request) async {
    if (!isConfigured) throw const AiFailure(AiFailureKind.notConfigured);

    final headers = {
      HttpHeaders.contentTypeHeader: 'application/json; charset=utf-8',
      HttpHeaders.acceptHeader: 'application/json',
      'x-goog-api-key': config.apiKey,
    };
    final body = jsonEncode({
      'systemInstruction': {
        'parts': [
          {'text': _systemInstruction},
        ],
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': jsonEncode(request.toJson())},
          ],
        },
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'responseSchema': _replySchema,
      },
    });

    final AiHttpResponse response;
    try {
      response = await _transport.post(
        config.endpoint,
        headers: headers,
        body: body,
      );
    } on TimeoutException {
      throw const AiFailure(AiFailureKind.timeout);
    } on SocketException {
      throw const AiFailure(AiFailureKind.offline);
    } on HandshakeException {
      throw const AiFailure(AiFailureKind.offline, detail: 'tls');
    } on HttpException {
      throw const AiFailure(AiFailureKind.offline);
    } on FormatException {
      throw const AiFailure(AiFailureKind.badResponse, detail: 'too large');
    }

    if (response.status == 200) return _parseReply(response.body);
    throw _failureFor(response);
  }

  static const _systemInstruction =
      'You answer questions about the user\'s own tracking data in the '
      'NOKKAM app. The user message is a JSON document with the question, the '
      'period, the figures in "context" and the "rules". Follow the rules. '
      'Reply only with JSON that matches the response schema.';

  /// Gemini's schema format: upper-case type names.
  static const _replySchema = {
    'type': 'OBJECT',
    'properties': {
      'summary': {'type': 'STRING'},
      'facts': {
        'type': 'ARRAY',
        'items': {'type': 'STRING'},
      },
      'suggestions': {
        'type': 'ARRAY',
        'items': {'type': 'STRING'},
      },
      'limitations': {
        'type': 'ARRAY',
        'items': {'type': 'STRING'},
      },
    },
    'required': ['summary'],
  };

  /// Reads the reply text from the first candidate. Thought parts, if any,
  /// are skipped. Anything that does not match the reply contract is a
  /// [AiFailureKind.badResponse].
  static AiReply _parseReply(String body) {
    const bad = AiFailureKind.badResponse;
    final Object? json;
    try {
      json = jsonDecode(body);
    } on FormatException {
      throw const AiFailure(bad, detail: 'not json');
    }
    if (json is! Map) throw const AiFailure(bad, detail: 'not an object');

    final candidates = json['candidates'];
    if (candidates is! List || candidates.isEmpty) {
      final feedback = json['promptFeedback'];
      final blocked = feedback is Map ? _token(feedback['blockReason']) : null;
      throw AiFailure(
        bad,
        detail: blocked == null ? 'no candidates' : 'blocked $blocked',
      );
    }
    final candidate = candidates.first;
    final content = candidate is Map ? candidate['content'] : null;
    final parts = content is Map ? content['parts'] : null;
    if (parts is! List) throw const AiFailure(bad, detail: 'no parts');

    final text = StringBuffer();
    for (final part in parts) {
      if (part is Map && part['thought'] != true && part['text'] is String) {
        text.write(part['text'] as String);
      }
    }
    if (text.isEmpty) throw const AiFailure(bad, detail: 'empty text');

    try {
      return AiReply.fromJson(jsonDecode(text.toString()));
    } on FormatException {
      throw const AiFailure(bad, detail: 'reply not in contract');
    }
  }

  /// Maps an error response to a failure. The detail holds the HTTP status
  /// and Google's status and reason words only, never the message or the key.
  static AiFailure _failureFor(AiHttpResponse r) {
    final info = _errorInfo(r.body);
    final detail = ['HTTP ${r.status}', ?info.status, ?info.reason].join(' ');

    switch (r.status) {
      case 400 when info.reason == 'API_KEY_INVALID':
        return AiFailure(AiFailureKind.unauthorized, detail: detail);
      case 400 when info.status == 'FAILED_PRECONDITION':
        return AiFailure(AiFailureKind.unavailable, detail: detail);
      case 400:
        return AiFailure(AiFailureKind.badRequest, detail: detail);
      case 401:
      case 403:
        return AiFailure(AiFailureKind.unauthorized, detail: detail);
      case 404:
        return AiFailure(AiFailureKind.modelUnavailable, detail: detail);
      case 429:
        final seconds = int.tryParse(r.retryAfter ?? '');
        return AiFailure(
          AiFailureKind.rateLimited,
          detail: detail,
          retryAfter: seconds == null || seconds <= 0
              ? null
              : Duration(seconds: seconds),
        );
      default:
        if (r.status >= 500) {
          return AiFailure(AiFailureKind.server, detail: detail);
        }
        return AiFailure(AiFailureKind.unknown, detail: detail);
    }
  }

  /// Google's status word and the first error reason, if present.
  static ({String? status, String? reason}) _errorInfo(String body) {
    try {
      final json = jsonDecode(body);
      final error = json is Map ? json['error'] : null;
      if (error is! Map) return (status: null, reason: null);
      String? reason;
      final details = error['details'];
      if (details is List) {
        for (final d in details) {
          if (d is Map) reason ??= _token(d['reason']);
        }
      }
      return (status: _token(error['status']), reason: reason);
    } on FormatException {
      return (status: null, reason: null);
    }
  }

  static String? _token(Object? v) =>
      v is String && RegExp(r'^[A-Z_]{1,60}$').hasMatch(v) ? v : null;
}
