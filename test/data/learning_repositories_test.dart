import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nokkam/data/books/google_books_api.dart';
import 'package:nokkam/data/database/app_database.dart';
import 'package:nokkam/data/repositories/drift_book_catalog_repository.dart';
import 'package:nokkam/data/repositories/drift_learning_repositories.dart';
import 'package:nokkam/data/repositories/drift_repositories.dart';
import 'package:nokkam/domain/models/book.dart';

import '../helpers/fakes.dart';
import '../helpers/legacy_health_schema.dart';
import '../helpers/legacy_schema.dart';

// Every title, author and number here is a made-up fixture. No test touches
// the network: Google Books is replaced by FakeBooksTransport.

String _volume(String id, {String title = 'Test Title', int? pages = 200}) =>
    '''
{"id":"$id","volumeInfo":{"title":"$title","authors":["Test Author"],
"publisher":"Test Press","publishedDate":"2020-05-01",
${pages == null ? '' : '"pageCount":$pages,'}
"industryIdentifiers":[{"type":"ISBN_13","identifier":"9780000000001"}],
"imageLinks":{"thumbnail":"http://books.example/cover.jpg"}}}''';

String _page(List<String> volumes, {int? total}) =>
    '{"totalItems":${total ?? volumes.length},"items":[${volumes.join(',')}]}';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late DriftBookRepository books;
  late DriftReadingSessionRepository sessions;
  late DriftReadingGoalRepository goals;
  final today = DateTime(2025, 3, 10);

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    books = DriftBookRepository(db);
    sessions = DriftReadingSessionRepository(db);
    goals = DriftReadingGoalRepository(db);
  });
  tearDown(() => db.close());

  Future<int> addBook(
    String title, {
    int? pages = 300,
    String? volumeId,
    String? isbn13,
    String? isbn10,
  }) async {
    final result = await books.addBook(
      BookDraft(
        title: title,
        totalPages: pages,
        volumeId: volumeId,
        isbn13: isbn13,
        isbn10: isbn10,
      ),
    );
    return result.id!;
  }

  ReadingSessionDraft read(int from, int to, {DateTime? on}) =>
      ReadingSessionDraft(date: on ?? today, startPage: from, endPage: to);

  group('books', () {
    test('add manually, view, edit and delete', () async {
      final id = await addBook('Manual Book');
      var book = (await books.getBook(id))!;
      expect(book.title, 'Manual Book');
      expect(book.status, BookStatus.notStarted);
      expect(book.volumeId, isNull);

      await books.updateBook(
        id,
        const BookDraft(title: 'Renamed', author: 'Someone', totalPages: 250),
      );
      book = (await books.getBook(id))!;
      expect(book.title, 'Renamed');
      expect(book.author, 'Someone');
      expect(book.totalPages, 250);

      await books.deleteBook(id);
      expect(await books.getBook(id), isNull);
      expect(await books.watchBooks().first, isEmpty);
    });

    test('a book can have an unknown page count', () async {
      final id = await addBook('No pages', pages: null);
      final book = (await books.getBook(id))!;
      expect(book.totalPages, isNull);
      expect(book.remainingPages, isNull);
      expect(book.progressFraction, isNull);
      await books.setCurrentPage(id, 40, today: today);
      expect((await books.getBook(id))!.currentPage, 40);
    });

    test('favourite toggles', () async {
      final id = await addBook('Fav');
      await books.setFavourite(id, true);
      expect((await books.getBook(id))!.isFavourite, isTrue);
      await books.setFavourite(id, false);
      expect((await books.getBook(id))!.isFavourite, isFalse);
    });

    test('duplicates are found by volume ID, ISBN-13 and ISBN-10', () async {
      final id = await addBook(
        'Original',
        volumeId: 'vol1',
        isbn13: '9780000000001',
        isbn10: '0000000001',
      );

      for (final draft in const [
        BookDraft(title: 'Same volume', volumeId: 'vol1'),
        BookDraft(title: 'Same ISBN-13', isbn13: '9780000000001'),
        BookDraft(title: 'Same ISBN-10', isbn10: '0000000001'),
      ]) {
        final result = await books.addBook(draft);
        expect(result.wasAdded, isFalse, reason: draft.title);
        expect(result.duplicateOf!.id, id);
      }
      expect(await books.watchBooks().first, hasLength(1));
    });

    test('manual books may share a title', () async {
      await addBook('Same title');
      await addBook('Same title');
      expect(await books.watchBooks().first, hasLength(2));
    });

    test('adding from a Google volume copies metadata', () async {
      const volume = BookVolume(
        volumeId: 'g1',
        title: 'From Google',
        authors: ['A One', 'B Two'],
        description: 'About it',
        publisher: 'Press',
        publishedDate: '2019',
        pageCount: 321,
        isbn13: '9780000000002',
        coverUrl: 'https://books.example/c.jpg',
      );
      final result = await books.addBook(BookDraft.fromVolume(volume));
      final book = (await books.getBook(result.id!))!;
      expect(book.volumeId, 'g1');
      expect(book.author, 'A One, B Two');
      expect(book.totalPages, 321);
      expect(book.publisher, 'Press');
      expect(book.description, 'About it');
      expect(book.currentPage, 0);
      expect(book.status, BookStatus.notStarted);
    });

    test('setStatus and setCurrentPage keep progress consistent', () async {
      final id = await addBook('Progress', pages: 100);
      await books.setCurrentPage(id, 30, today: today);
      var book = (await books.getBook(id))!;
      expect(book.status, BookStatus.reading);
      expect(book.startDate, isNotNull);

      await books.setCurrentPage(id, 100, today: today);
      book = (await books.getBook(id))!;
      expect(book.status, BookStatus.completed);
      expect(book.completedDate, isNotNull);

      await books.setStatus(id, BookStatus.paused, today: today);
      book = (await books.getBook(id))!;
      expect(book.status, BookStatus.paused);
      expect(book.completedDate, isNull);
    });
  });

  group('reading sessions', () {
    test('logging moves the book forward and keeps the session', () async {
      final id = await addBook('Log', pages: 100);
      await sessions.logSession(id, read(0, 25));
      final book = (await books.getBook(id))!;
      expect(book.currentPage, 25);
      expect(book.status, BookStatus.reading);

      final list = await sessions.watchForBook(id).first;
      expect(list.single.pagesRead, 25);
      expect(list.single.bookTitle, 'Log');
    });

    test('reaching the last page completes the book', () async {
      final id = await addBook('Done', pages: 50);
      await sessions.logSession(id, read(0, 50));
      expect((await books.getBook(id))!.status, BookStatus.completed);
    });

    test('an overlapping range on the same day is rejected', () async {
      final id = await addBook('Overlap');
      await sessions.logSession(id, read(0, 20));
      await expectLater(
        sessions.logSession(id, read(10, 30)),
        throwsA(isA<SessionConflict>()),
      );
      expect(await sessions.watchForBook(id).first, hasLength(1));
      expect((await books.getBook(id))!.currentPage, 20);
    });

    test('adjacent ranges and other days are accepted', () async {
      final id = await addBook('Adjacent');
      await sessions.logSession(id, read(0, 20));
      await sessions.logSession(id, read(20, 30));
      await sessions.logSession(
        id,
        read(0, 10, on: today.subtract(const Duration(days: 1))),
      );
      expect(await sessions.watchForBook(id).first, hasLength(3));
    });

    test('editing and deleting a session never changes the page', () async {
      final id = await addBook('Edit', pages: 100);
      final first = await sessions.logSession(id, read(0, 20));
      await sessions.logSession(id, read(20, 40));
      expect((await books.getBook(id))!.currentPage, 40);

      await sessions.updateSession(first, read(0, 15));
      expect((await books.getBook(id))!.currentPage, 40);
      expect(
        (await sessions.watchForBook(id).first).map((s) => s.pagesRead).toSet(),
        {15, 20},
      );

      await sessions.deleteSession(first);
      expect((await books.getBook(id))!.currentPage, 40);
      expect(await sessions.watchForBook(id).first, hasLength(1));
    });

    test('an edit may keep its own range without conflicting', () async {
      final id = await addBook('Self');
      final s = await sessions.logSession(id, read(0, 20));
      await sessions.updateSession(s, read(0, 20));
      expect(await sessions.watchForBook(id).first, hasLength(1));
    });

    test('history survives page edits, status edits and book edits', () async {
      final id = await addBook('Stable', pages: 100);
      await sessions.logSession(id, read(0, 30));

      await books.setCurrentPage(id, 5, today: today);
      await books.setStatus(id, BookStatus.paused, today: today);
      await books.updateBook(id, const BookDraft(title: 'New name'));

      final all = await sessions.watchAll().first;
      expect(all, hasLength(1));
      expect(all.single.pagesRead, 30);
    });

    test('deleting a book keeps its sessions and their title', () async {
      final id = await addBook('Gone', pages: 100);
      await sessions.logSession(id, read(0, 30));
      await books.deleteBook(id);

      final all = await sessions.watchAll().first;
      expect(all, hasLength(1));
      expect(all.single.bookId, isNull);
      expect(all.single.bookTitle, 'Gone');
      expect(all.single.pagesRead, 30);
    });

    test('logging against a missing book throws BookNotFound', () async {
      await expectLater(
        sessions.logSession(999, read(0, 10)),
        throwsA(isA<BookNotFound>()),
      );
    });

    test('works with no transport at all (offline)', () async {
      // Nothing in this group builds a catalogue or transport. Library,
      // progress and sessions need only the local database.
      final id = await addBook('Offline');
      await sessions.logSession(id, read(0, 10));
      expect(await sessions.watchAll().first, hasLength(1));
    });
  });

  group('goals', () {
    test('start with no goal and can be saved, changed and cleared', () async {
      expect(await goals.watchGoals().first, ReadingGoals.none);

      await goals.saveGoals(const ReadingGoals(dailyPages: 20));
      expect((await goals.watchGoals().first).dailyPages, 20);
      expect((await goals.watchGoals().first).weeklyPages, isNull);

      await goals.saveGoals(
        const ReadingGoals(dailyPages: 30, weeklyPages: 150),
      );
      final g = await goals.watchGoals().first;
      expect(g.dailyPages, 30);
      expect(g.weeklyPages, 150);

      await goals.saveGoals(ReadingGoals.none);
      expect(await goals.watchGoals().first, ReadingGoals.none);
    });
  });

  group('catalogue', () {
    late FakeBooksTransport transport;
    late String? key;
    late DateTime now;
    late DriftBookCatalogRepository catalog;

    setUp(() {
      transport = FakeBooksTransport();
      key = 'test-key';
      now = DateTime(2025, 3, 10, 9);
      catalog = DriftBookCatalogRepository(
        db,
        GoogleBooksApi(transport: transport, apiKey: () async => key),
        clock: () => now,
      );
    });

    test('sends the documented parameters and the key', () async {
      transport.respond(_page([_volume('a')]));
      await catalog.search('intitle:"x"', startIndex: 20);
      final q = transport.requests.single.queryParameters;
      expect(transport.requests.single.host, 'www.googleapis.com');
      expect(transport.requests.single.path, '/books/v1/volumes');
      expect(q['q'], 'intitle:"x"');
      expect(q['startIndex'], '20');
      expect(q['maxResults'], '20');
      expect(q['printType'], 'books');
      expect(q['key'], 'test-key');
    });

    test('omits the key when none is saved', () async {
      key = null;
      transport.respond(_page([_volume('a')]));
      await catalog.search('x');
      expect(transport.requests.single.queryParameters, isNot(contains('key')));
    });

    test('parses results and tolerates missing fields', () async {
      transport.respond(
        _page([
          _volume('a', pages: null),
          '{"id":"bare","volumeInfo":{"title":"Bare"}}',
        ]),
      );
      final result = await catalog.search('x');
      expect(result.items, hasLength(2));
      expect(result.items.first.pageCount, isNull);
      expect(result.items.first.isbn13, '9780000000001');
      expect(result.items.last.authors, isEmpty);
      expect(result.items.last.coverUrl, isNull);
      expect(result.fromCache, isFalse);
    });

    test('an empty result is a result, not an error', () async {
      transport.respond('{"totalItems":0}');
      final result = await catalog.search('nothing');
      expect(result.items, isEmpty);
      expect(result.totalItems, 0);
    });

    test('a fresh cache avoids a second request', () async {
      transport.respond(_page([_volume('a'), _volume('b')]));
      await catalog.search('x');
      now = now.add(const Duration(hours: 23));
      final again = await catalog.search('x');
      expect(transport.requests, hasLength(1));
      expect(again.fromCache, isTrue);
      expect(again.items.map((v) => v.volumeId), ['a', 'b']);
      expect(again.offlineFallback, isNull);
    });

    test('pages are cached separately', () async {
      transport.respond(_page([_volume('a')], total: 40));
      transport.respond(_page([_volume('b')], total: 40));
      await catalog.search('x');
      final second = await catalog.search('x', startIndex: 20);
      expect(second.items.single.volumeId, 'b');
      expect(transport.requests, hasLength(2));
    });

    test('forceRefresh asks again', () async {
      transport.respond(_page([_volume('a')]));
      transport.respond(_page([_volume('a', title: 'Updated')]));
      await catalog.search('x');
      final r = await catalog.search('x', forceRefresh: true);
      expect(transport.requests, hasLength(2));
      expect(r.items.single.title, 'Updated');
    });

    test('a stale cache is refreshed when online', () async {
      transport.respond(_page([_volume('a')]));
      transport.respond(_page([_volume('a', title: 'Newer')]));
      await catalog.search('x');
      now = now.add(const Duration(hours: 25));
      final r = await catalog.search('x');
      expect(r.items.single.title, 'Newer');
      expect(r.fromCache, isFalse);
    });

    test('offline with a stale cache returns it and says why', () async {
      transport.respond(_page([_volume('a')]));
      await catalog.search('x');
      now = now.add(const Duration(days: 3));
      transport.fail(const SocketException('no network'));

      final r = await catalog.search('x');
      expect(r.fromCache, isTrue);
      expect(r.items.single.volumeId, 'a');
      expect(r.offlineFallback!.kind, BookCatalogFailureKind.offline);
    });

    test('offline with no cache throws an offline failure', () async {
      transport.fail(const SocketException('no network'));
      await expectLater(
        catalog.search('x'),
        throwsA(
          isA<BookCatalogFailure>().having(
            (f) => f.kind,
            'kind',
            BookCatalogFailureKind.offline,
          ),
        ),
      );
    });

    test('a timeout counts as offline', () async {
      transport.fail(TimeoutException('slow'));
      await expectLater(
        catalog.search('x'),
        throwsA(
          isA<BookCatalogFailure>().having(
            (f) => f.kind,
            'kind',
            BookCatalogFailureKind.offline,
          ),
        ),
      );
    });

    final failures = <String, (int, String, BookCatalogFailureKind)>{
      'HTTP 429': (429, '{}', BookCatalogFailureKind.rateLimited),
      '403 quota': (
        403,
        '{"error":{"errors":[{"reason":"dailyLimitExceeded"}]}}',
        BookCatalogFailureKind.rateLimited,
      ),
      '403 other': (
        403,
        '{"error":{"message":"Forbidden"}}',
        BookCatalogFailureKind.badKey,
      ),
      '401': (401, '{}', BookCatalogFailureKind.badKey),
      '400 key': (
        400,
        '{"error":{"message":"API key not valid"}}',
        BookCatalogFailureKind.badKey,
      ),
      '503': (503, '', BookCatalogFailureKind.server),
      'not JSON': (200, '<html>', BookCatalogFailureKind.unexpected),
    };
    for (final entry in failures.entries) {
      test('${entry.key} maps to ${entry.value.$3.name}', () async {
        transport.respond(entry.value.$2, status: entry.value.$1);
        await expectLater(
          catalog.search('x'),
          throwsA(
            isA<BookCatalogFailure>().having(
              (f) => f.kind,
              'kind',
              entry.value.$3,
            ),
          ),
        );
      });
    }

    test('a failure never contains the API key', () async {
      transport.respond('{}', status: 429);
      try {
        await catalog.search('x');
        fail('expected a failure');
      } on BookCatalogFailure catch (f) {
        expect(f.toString(), isNot(contains('test-key')));
      }
    });

    test('a rate limit with a cache falls back to it', () async {
      transport.respond(_page([_volume('a')]));
      await catalog.search('x');
      now = now.add(const Duration(days: 2));
      transport.respond('{}', status: 429);
      final r = await catalog.search('x');
      expect(r.fromCache, isTrue);
      expect(r.offlineFallback!.kind, BookCatalogFailureKind.rateLimited);
    });

    test('cached metadata is available by volume ID', () async {
      transport.respond(_page([_volume('a', title: 'Cached one')]));
      await catalog.search('x');
      final v = await catalog.cachedVolume('a');
      expect(v!.title, 'Cached one');
      expect(v.authors, ['Test Author']);
      expect(v.pageCount, 200);
      expect(await catalog.cachedVolume('missing'), isNull);
    });

    test('old searches are pruned after 30 days', () async {
      transport.respond(_page([_volume('a')]));
      transport.respond(_page([_volume('b')]));
      await catalog.search('old');
      now = now.add(const Duration(days: 31));
      await catalog.search('new');
      final rows = await db.select(db.bookSearchCache).get();
      expect(rows.map((r) => r.cacheKey), ['new|0']);
    });

    test('searching never touches personal data', () async {
      final id = await addBook('Mine', volumeId: 'a', pages: 111);
      await books.setCurrentPage(id, 50, today: today);
      await books.updateBook(
        id,
        const BookDraft(
          title: 'Mine',
          totalPages: 111,
          currentPage: 50,
          volumeId: 'a',
          notes: 'my notes',
          rating: 4,
        ),
      );
      transport.respond(_page([_volume('a', title: 'Different', pages: 999)]));
      await catalog.search('x');

      final book = (await books.getBook(id))!;
      expect(book.title, 'Mine');
      expect(book.totalPages, 111);
      expect(book.currentPage, 50);
      expect(book.notes, 'my notes');
      expect(book.rating, 4);
    });
  });

  group('settings', () {
    test('the API key is saved, read and cleared', () async {
      final settings = DriftSettingsRepository(db);
      expect(await settings.watchBooksApiKey().first, isNull);
      await settings.setBooksApiKey('abc');
      expect(await settings.watchBooksApiKey().first, 'abc');
      await settings.setBooksApiKey(null);
      expect(await settings.watchBooksApiKey().first, isNull);
    });
  });

  group('migration', () {
    test('schema 3 data survives the upgrade to schema 4', () async {
      final upgraded = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            legacyHabitTablesSql.forEach(raw.execute);
            legacyHealthTablesSql.forEach(raw.execute);
            // A real schema 3 database also has foods (created in schema 3).
            raw.execute(
              'CREATE TABLE foods (id INTEGER PRIMARY KEY, name TEXT)',
            );
            raw.execute(
              'CREATE TABLE app_settings ('
              'setting_key TEXT NOT NULL PRIMARY KEY, '
              'setting_value TEXT NOT NULL)',
            );
            raw.execute(
              "INSERT INTO app_settings VALUES ('theme_mode', 'dark')",
            );
            raw.execute('PRAGMA user_version = 3');
          },
        ),
      );
      addTearDown(upgraded.close);

      // Old data is intact.
      final old = await upgraded.select(upgraded.appSettings).get();
      expect(old.single.settingValue, 'dark');

      // The new tables work.
      final repo = DriftBookRepository(upgraded);
      final result = await repo.addBook(const BookDraft(title: 'After'));
      expect(result.wasAdded, isTrue);
      final log = DriftReadingSessionRepository(upgraded);
      await log.logSession(
        result.id!,
        ReadingSessionDraft(date: today, startPage: 0, endPage: 5),
      );
      expect(await log.watchAll().first, hasLength(1));
      await DriftReadingGoalRepository(upgraded)
          .saveGoals(const ReadingGoals(dailyPages: 10));

      // The indexes were created.
      final indexes = await upgraded
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'index' "
            "AND name LIKE 'personal_books_%' OR name LIKE 'reading_sessions_%'",
          )
          .get();
      expect(
        indexes.map((r) => r.read<String>('name')),
        containsAll([
          'personal_books_status',
          'personal_books_title',
          'reading_sessions_date',
          'reading_sessions_book_date',
        ]),
      );
    });
  });
}
