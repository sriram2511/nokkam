import 'dart:convert';

import 'package:drift/drift.dart';

import '../../domain/models/book.dart';
import '../../domain/repositories/repositories.dart';
import '../../domain/services/google_books_parser.dart';
import '../books/google_books_api.dart';
import '../database/app_database.dart';

/// Google Books search with a local cache in two tables:
///  * `book_search_cache`: which volumes a query and offset returned.
///  * `book_metadata_cache`: the volumes themselves.
/// Neither is a personal record. Nothing here reads or writes `personal_books`
/// or `reading_sessions`.
class DriftBookCatalogRepository implements BookCatalogRepository {
  DriftBookCatalogRepository(
    this._db,
    this._api, {
    DateTime Function()? clock,
    this.freshFor = const Duration(hours: 24),
    this.keepSearchesFor = const Duration(days: 30),
  }) : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final GoogleBooksApi _api;
  final DateTime Function() _clock;

  /// A saved search younger than this is reused without a request.
  final Duration freshFor;

  /// Saved searches older than this are deleted when a new one is saved.
  final Duration keepSearchesFor;

  static String _key(String query, int startIndex) => '$query|$startIndex';

  @override
  Future<BookSearchResult> search(
    String query, {
    int startIndex = 0,
    bool forceRefresh = false,
  }) async {
    final cached = await _read(query, startIndex);
    final now = _clock();
    if (!forceRefresh &&
        cached != null &&
        now.difference(cached.fetchedAt) < freshFor) {
      return cached;
    }
    try {
      final page = await _api.search(query, startIndex: startIndex);
      await _write(query, startIndex, page, now);
      return BookSearchResult(
        query: query,
        startIndex: startIndex,
        items: page.items,
        totalItems: page.totalItems,
        fetchedAt: now,
      );
    } on BookCatalogFailure catch (failure) {
      if (cached != null) {
        return BookSearchResult(
          query: cached.query,
          startIndex: cached.startIndex,
          items: cached.items,
          totalItems: cached.totalItems,
          fetchedAt: cached.fetchedAt,
          fromCache: true,
          offlineFallback: failure,
        );
      }
      rethrow;
    }
  }

  @override
  Future<BookVolume?> cachedVolume(String volumeId) async {
    final row = await (_db.select(
      _db.bookMetadataCache,
    )..where((v) => v.volumeId.equals(volumeId))).getSingleOrNull();
    return row == null ? null : _toVolume(row);
  }

  Future<BookSearchResult?> _read(String query, int startIndex) async {
    final row =
        await (_db.select(_db.bookSearchCache)
              ..where((s) => s.cacheKey.equals(_key(query, startIndex))))
            .getSingleOrNull();
    if (row == null) return null;

    final ids = (jsonDecode(row.volumeIds) as List).cast<String>();
    final rows = ids.isEmpty
        ? <BookMetadataRow>[]
        : await (_db.select(
            _db.bookMetadataCache,
          )..where((v) => v.volumeId.isIn(ids))).get();
    final byId = {for (final r in rows) r.volumeId: r};
    // A missing volume means the cache is incomplete. Treat it as a miss.
    if (ids.any((id) => !byId.containsKey(id))) return null;

    return BookSearchResult(
      query: query,
      startIndex: startIndex,
      items: [for (final id in ids) _toVolume(byId[id]!)],
      totalItems: row.totalItems,
      fetchedAt: row.fetchedAt,
      fromCache: true,
    );
  }

  Future<void> _write(
    String query,
    int startIndex,
    ParsedSearch page,
    DateTime now,
  ) {
    return _db.transaction(() async {
      for (final v in page.items) {
        await _db
            .into(_db.bookMetadataCache)
            .insertOnConflictUpdate(
              BookMetadataCacheCompanion.insert(
                volumeId: v.volumeId,
                title: v.title,
                subtitle: Value(v.subtitle),
                authors: Value(jsonEncode(v.authors)),
                description: Value(v.description),
                publisher: Value(v.publisher),
                publishedDate: Value(v.publishedDate),
                pageCount: Value(v.pageCount),
                isbn10: Value(v.isbn10),
                isbn13: Value(v.isbn13),
                categories: Value(jsonEncode(v.categories)),
                language: Value(v.language),
                coverUrl: Value(v.coverUrl),
                previewLink: Value(v.previewLink),
                infoLink: Value(v.infoLink),
                fetchedAt: now,
              ),
            );
      }
      await _db
          .into(_db.bookSearchCache)
          .insertOnConflictUpdate(
            BookSearchCacheCompanion.insert(
              cacheKey: _key(query, startIndex),
              totalItems: page.totalItems,
              volumeIds: jsonEncode([for (final v in page.items) v.volumeId]),
              fetchedAt: now,
            ),
          );
      await (_db.delete(_db.bookSearchCache)..where(
            (s) =>
                s.fetchedAt.isSmallerThanValue(now.subtract(keepSearchesFor)),
          ))
          .go();
    });
  }

  BookVolume _toVolume(BookMetadataRow r) => BookVolume(
    volumeId: r.volumeId,
    title: r.title,
    subtitle: r.subtitle,
    authors: (jsonDecode(r.authors) as List).cast<String>(),
    description: r.description,
    publisher: r.publisher,
    publishedDate: r.publishedDate,
    pageCount: r.pageCount,
    isbn10: r.isbn10,
    isbn13: r.isbn13,
    categories: (jsonDecode(r.categories) as List).cast<String>(),
    language: r.language,
    coverUrl: r.coverUrl,
    previewLink: r.previewLink,
    infoLink: r.infoLink,
  );
}
