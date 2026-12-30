import 'dart:convert';

import '../models/book.dart';

/// What to look for in a search.
enum SearchField {
  all('All'),
  title('Title'),
  author('Author'),
  isbn('ISBN');

  const SearchField(this.label);
  final String label;
}

/// Turns what the user typed into a Google Books `q` value.
abstract final class BookQueryBuilder {
  /// Null when there is nothing to search for.
  static String? build(String raw, SearchField field) {
    final text = raw
        .replaceAll('"', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (text.isEmpty) return null;

    final compact = text.replaceAll(RegExp(r'[\s-]'), '');
    final looksLikeIsbn = RegExp(r'^(\d{13}|\d{9}[\dXx])$').hasMatch(compact);
    if (field == SearchField.isbn ||
        (field == SearchField.all && looksLikeIsbn)) {
      final digits = compact.toUpperCase();
      return digits.isEmpty ? null : 'isbn:$digits';
    }
    return switch (field) {
      SearchField.title => 'intitle:"$text"',
      SearchField.author => 'inauthor:"$text"',
      _ => text,
    };
  }
}

/// A parsed search response.
class ParsedSearch {
  const ParsedSearch({required this.totalItems, required this.items});
  final int totalItems;
  final List<BookVolume> items;
}

/// Reads Google Books Volumes API responses. Any field except `id` can be
/// missing or oddly typed, so nothing here assumes it is present.
abstract final class GoogleBooksParser {
  static ParsedSearch parseSearch(String body) {
    final Object? json;
    try {
      json = jsonDecode(body);
    } on FormatException {
      throw const BookCatalogFailure(
        BookCatalogFailureKind.unexpected,
        'Response was not JSON',
      );
    }
    if (json is! Map<String, dynamic>) {
      throw const BookCatalogFailure(
        BookCatalogFailureKind.unexpected,
        'Unexpected response shape',
      );
    }
    final rawItems = json['items'];
    final items = <BookVolume>[];
    if (rawItems is List) {
      for (final item in rawItems) {
        if (item is Map<String, dynamic>) {
          final v = parseVolume(item);
          if (v != null) items.add(v);
        }
      }
    }
    final total = json['totalItems'];
    return ParsedSearch(
      totalItems: total is int ? total : items.length,
      items: items,
    );
  }

  /// One `books#volume`. Null when it has no usable ID.
  static BookVolume? parseVolume(Map<String, dynamic> json) {
    final id = _string(json['id']);
    if (id == null) return null;
    final info = json['volumeInfo'];
    final v = info is Map<String, dynamic> ? info : const <String, dynamic>{};

    String? isbn10;
    String? isbn13;
    final ids = v['industryIdentifiers'];
    if (ids is List) {
      for (final e in ids) {
        if (e is! Map<String, dynamic>) continue;
        final value = _string(e['identifier'])?.replaceAll('-', '');
        if (value == null) continue;
        if (e['type'] == 'ISBN_10') isbn10 ??= value;
        if (e['type'] == 'ISBN_13') isbn13 ??= value;
      }
    }

    final pages = v['pageCount'];
    return BookVolume(
      volumeId: id,
      title: _string(v['title']) ?? 'Untitled',
      subtitle: _string(v['subtitle']),
      authors: _strings(v['authors']),
      description: cleanDescription(_string(v['description'])),
      publisher: _string(v['publisher']),
      publishedDate: _string(v['publishedDate']),
      pageCount: pages is int && pages > 0 ? pages : null,
      isbn10: isbn10,
      isbn13: isbn13,
      categories: _strings(v['categories']),
      language: _string(v['language']),
      coverUrl: coverUrl(v['imageLinks']),
      previewLink: _httpsUrl(_string(v['previewLink'])),
      infoLink: _httpsUrl(_string(v['infoLink'])),
    );
  }

  /// The best available cover. Google returns plain `http` links, which
  /// Android blocks, so they are upgraded to `https`.
  static String? coverUrl(Object? imageLinks) {
    if (imageLinks is! Map<String, dynamic>) return null;
    for (final key in const [
      'thumbnail',
      'smallThumbnail',
      'small',
      'medium',
    ]) {
      final url = _httpsUrl(_string(imageLinks[key]));
      if (url != null) return url.replaceAll('&edge=curl', '');
    }
    return null;
  }

  /// Plain text from a description that may contain simple HTML.
  static String? cleanDescription(String? raw) {
    if (raw == null) return null;
    var s = raw
        .replaceAll(RegExp(r'<\s*br\s*/?\s*>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</\s*p\s*>', caseSensitive: false), '\n\n')
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&nbsp;', ' ');
    s = s.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
    return s.isEmpty ? null : s;
  }

  static String? _string(Object? v) {
    if (v is! String) return null;
    final t = v.trim();
    return t.isEmpty ? null : t;
  }

  static List<String> _strings(Object? v) => v is List
      ? [
          for (final e in v)
            if (_string(e) != null) _string(e)!,
        ]
      : const [];

  static String? _httpsUrl(String? url) {
    if (url == null) return null;
    return url.startsWith('http://') ? 'https://${url.substring(7)}' : url;
  }
}
