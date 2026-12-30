import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../domain/models/book.dart';
import '../../domain/services/google_books_parser.dart';

class BooksHttpResponse {
  const BooksHttpResponse(this.status, this.body);
  final int status;
  final String body;
}

/// The only place that touches the network. Tests replace it.
abstract interface class BooksTransport {
  /// Throws a [SocketException], [TimeoutException] or [HttpException] when
  /// the request cannot be completed.
  Future<BooksHttpResponse> get(Uri uri);
}

/// Plain `dart:io` transport. No extra package needed.
class IoBooksTransport implements BooksTransport {
  const IoBooksTransport({
    this.connectTimeout = const Duration(seconds: 10),
    this.responseTimeout = const Duration(seconds: 20),
  });

  final Duration connectTimeout;
  final Duration responseTimeout;

  @override
  Future<BooksHttpResponse> get(Uri uri) async {
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final request = await client.getUrl(uri).timeout(connectTimeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(responseTimeout);
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(responseTimeout);
      return BooksHttpResponse(response.statusCode, body);
    } finally {
      client.close(force: true);
    }
  }
}

/// Google Books Volumes API (`books/v1/volumes`), public data only. Used to
/// find books. It never receives personal reading data.
class GoogleBooksApi {
  GoogleBooksApi({required this.transport, required this.apiKey});

  final BooksTransport transport;

  /// Supplies the API key at request time, or null for none. The key is never
  /// stored in this class or written to logs.
  final Future<String?> Function() apiKey;

  static const _host = 'www.googleapis.com';
  static const _path = '/books/v1/volumes';

  /// The API allows at most 40.
  static const pageSize = 20;

  Future<ParsedSearch> search(
    String query, {
    int startIndex = 0,
    int maxResults = pageSize,
  }) async {
    final key = await apiKey();
    final uri = Uri.https(_host, _path, {
      'q': query,
      'startIndex': '$startIndex',
      'maxResults': '$maxResults',
      'printType': 'books',
      if (key != null && key.isNotEmpty) 'key': key,
    });

    final BooksHttpResponse response;
    try {
      response = await transport.get(uri);
    } on TimeoutException {
      throw const BookCatalogFailure(
        BookCatalogFailureKind.offline,
        'Timed out',
      );
    } on SocketException {
      throw const BookCatalogFailure(BookCatalogFailureKind.offline);
    } on HandshakeException {
      throw const BookCatalogFailure(BookCatalogFailureKind.offline);
    } on HttpException {
      throw const BookCatalogFailure(BookCatalogFailureKind.offline);
    }

    final s = response.status;
    if (s == 200) return GoogleBooksParser.parseSearch(response.body);
    throw _failureFor(s, response.body);
  }

  /// Maps an error response. Never includes the request URL, which carries
  /// the key.
  static BookCatalogFailure _failureFor(int status, String body) {
    final reason = _errorReason(body);
    final text = body.toLowerCase();
    if (status == 429) {
      return const BookCatalogFailure(
        BookCatalogFailureKind.rateLimited,
        'HTTP 429',
      );
    }
    if (status == 403) {
      const quota = {
        'ratelimitexceeded',
        'dailylimitexceeded',
        'userratelimitexceeded',
        'quotaexceeded',
      };
      if (quota.contains(reason?.toLowerCase()) || text.contains('quota')) {
        return const BookCatalogFailure(
          BookCatalogFailureKind.rateLimited,
          'HTTP 403 quota',
        );
      }
      return const BookCatalogFailure(
        BookCatalogFailureKind.badKey,
        'HTTP 403',
      );
    }
    if (status == 401) {
      return const BookCatalogFailure(
        BookCatalogFailureKind.badKey,
        'HTTP 401',
      );
    }
    if (status == 400 && text.contains('api key')) {
      return const BookCatalogFailure(
        BookCatalogFailureKind.badKey,
        'HTTP 400',
      );
    }
    if (status >= 500) {
      return BookCatalogFailure(BookCatalogFailureKind.server, 'HTTP $status');
    }
    return BookCatalogFailure(
      BookCatalogFailureKind.unexpected,
      'HTTP $status',
    );
  }

  static String? _errorReason(String body) {
    try {
      final json = jsonDecode(body);
      final error = json is Map ? json['error'] : null;
      final errors = error is Map ? error['errors'] : null;
      if (errors is List && errors.isNotEmpty && errors.first is Map) {
        return (errors.first as Map)['reason']?.toString();
      }
    } on FormatException {
      // Not JSON. Fall through.
    }
    return null;
  }
}
