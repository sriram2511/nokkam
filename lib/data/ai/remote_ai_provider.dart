import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../domain/models/ai.dart';
import '../../domain/services/ai_provider.dart';

/// Where the backend lives. The URL is never in source: it comes from a build
/// option (`--dart-define=NOKKAM_AI_BACKEND_URL=https://...`). The app holds
/// no model API key. The backend does.
class AiBackendConfig {
  const AiBackendConfig({this.baseUrl, this.allowInsecure = false});

  /// Reads `NOKKAM_AI_BACKEND_URL` from the build. Plain http is accepted in
  /// debug builds only, for a backend on the local network.
  factory AiBackendConfig.fromEnvironment({required bool debug}) {
    const url = String.fromEnvironment('NOKKAM_AI_BACKEND_URL');
    return AiBackendConfig(
      baseUrl: url.isEmpty ? null : url,
      allowInsecure: debug,
    );
  }

  final String? baseUrl;
  final bool allowInsecure;

  static const path = '/v1/assistant/respond';

  /// The full endpoint, or null when no valid URL is configured.
  Uri? get endpoint {
    final raw = baseUrl?.trim();
    if (raw == null || raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasAuthority || uri.host.isEmpty) return null;
    final secure = uri.scheme == 'https';
    if (!secure && !(allowInsecure && uri.scheme == 'http')) return null;
    final base = uri.path.endsWith('/')
        ? uri.path.substring(0, uri.path.length - 1)
        : uri.path;
    return uri.replace(path: '$base$path', query: null, fragment: null);
  }
}

class AiHttpResponse {
  const AiHttpResponse(this.status, this.body, {this.retryAfter});
  final int status;
  final String body;

  /// The Retry-After header, as sent.
  final String? retryAfter;
}

/// The only code that touches the network for AI. Tests replace it.
abstract interface class AiTransport {
  /// Throws [SocketException], [HandshakeException], [HttpException] or
  /// [TimeoutException] when the request cannot be completed, and
  /// [FormatException] when the response is too large.
  Future<AiHttpResponse> post(
    Uri uri, {
    required Map<String, String> headers,
    required String body,
  });
}

/// Plain `dart:io` transport. No extra package needed. It never follows
/// redirects, so the payload goes only to the configured address.
class IoAiTransport implements AiTransport {
  const IoAiTransport({
    this.connectTimeout = const Duration(seconds: 10),
    this.responseTimeout = const Duration(seconds: 40),
    this.maxResponseBytes = 256 * 1024,
  });

  final Duration connectTimeout;
  final Duration responseTimeout;
  final int maxResponseBytes;

  @override
  Future<AiHttpResponse> post(
    Uri uri, {
    required Map<String, String> headers,
    required String body,
  }) async {
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final request = await client.postUrl(uri).timeout(connectTimeout);
      request.followRedirects = false;
      headers.forEach(request.headers.set);
      request.add(utf8.encode(body));
      final response = await request.close().timeout(responseTimeout);

      final bytes = <int>[];
      await for (final chunk in response.timeout(responseTimeout)) {
        bytes.addAll(chunk);
        if (bytes.length > maxResponseBytes) {
          throw const FormatException('Response too large.');
        }
      }
      return AiHttpResponse(
        response.statusCode,
        utf8.decode(bytes, allowMalformed: true),
        retryAfter: response.headers.value(HttpHeaders.retryAfterHeader),
      );
    } finally {
      client.close(force: true);
    }
  }
}

/// Sends the request to a backend that you run. See the README for the
/// request and response contract.
///
/// - No API key is held here. [auth] can supply a bearer token later.
/// - One attempt per call. The user retries explicitly, so a request is
///   never repeated behind their back.
class RemoteAiProvider implements AiProvider {
  RemoteAiProvider({
    required this.config,
    required this._transport,
    this._auth = const NoAuthTokenSource(),
  });

  final AiBackendConfig config;
  final AiTransport _transport;
  final AuthTokenSource _auth;

  @override
  String get id => remoteAiProviderId;

  @override
  String get displayName => 'AI backend';

  @override
  bool get isExternal => true;

  @override
  bool get isConfigured => config.endpoint != null;

  @override
  Future<AiReply> send(AiRequest request) async {
    final uri = config.endpoint;
    if (uri == null) throw const AiFailure(AiFailureKind.notConfigured);

    final token = await _auth.token();
    final headers = {
      HttpHeaders.contentTypeHeader: 'application/json; charset=utf-8',
      HttpHeaders.acceptHeader: 'application/json',
      if (token != null && token.isNotEmpty)
        HttpHeaders.authorizationHeader: 'Bearer $token',
    };

    final AiHttpResponse response;
    try {
      response = await _transport.post(
        uri,
        headers: headers,
        body: jsonEncode(request.toJson()),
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

    final status = response.status;
    if (status == 200) {
      try {
        return AiReply.fromJson(jsonDecode(response.body));
      } on FormatException catch (e) {
        throw AiFailure(AiFailureKind.badResponse, detail: e.message);
      }
    }
    throw _failureFor(response);
  }

  /// Maps an error response. The detail holds the status and the backend's
  /// short error code only, never the body.
  static AiFailure _failureFor(AiHttpResponse r) {
    final code = _errorCode(r.body);
    final detail = 'HTTP ${r.status}${code == null ? '' : ' $code'}';
    final s = r.status;
    if (s == 401 || s == 403) {
      return AiFailure(AiFailureKind.unauthorized, detail: detail);
    }
    if (s == 429) {
      final seconds = int.tryParse(r.retryAfter ?? '');
      return AiFailure(
        AiFailureKind.rateLimited,
        detail: detail,
        retryAfter: seconds == null || seconds <= 0
            ? null
            : Duration(seconds: seconds),
      );
    }
    if (s == 400 || s == 413 || s == 422) {
      return AiFailure(AiFailureKind.badRequest, detail: detail);
    }
    if (s >= 500) return AiFailure(AiFailureKind.server, detail: detail);
    return AiFailure(AiFailureKind.unknown, detail: detail);
  }

  static String? _errorCode(String body) {
    try {
      final json = jsonDecode(body);
      final error = json is Map ? json['error'] : null;
      final code = error is Map ? error['code'] : null;
      if (code is String && RegExp(r'^[a-z0-9_]{1,40}$').hasMatch(code)) {
        return code;
      }
    } on FormatException {
      // Not JSON. No code.
    }
    return null;
  }
}
