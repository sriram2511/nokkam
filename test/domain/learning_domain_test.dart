import 'package:flutter_test/flutter_test.dart';
import 'package:nokkam/domain/models/book.dart';
import 'package:nokkam/domain/services/google_books_parser.dart';
import 'package:nokkam/domain/services/reading_rules.dart';
import 'package:nokkam/domain/services/reading_stats.dart';

// All books and numbers here are made-up fixtures.

/// Wednesday 15 January 2025.
final _today = DateTime(2025, 1, 15);

PersonalBook _book({
  int? total = 200,
  int page = 0,
  BookStatus status = BookStatus.notStarted,
  DateTime? start,
  DateTime? completed,
}) => PersonalBook(
  id: 1,
  title: 'Test book',
  totalPages: total,
  currentPage: page,
  status: status,
  startDate: start,
  completedDate: completed,
);

int _sid = 1;
ReadingSession _session(
  DateTime day,
  int start,
  int end, {
  int? bookId = 1,
  String title = 'Test book',
  int? minutes,
}) => ReadingSession(
  id: _sid++,
  bookId: bookId,
  bookTitle: title,
  date: day,
  startPage: start,
  endPage: end,
  durationMinutes: minutes,
);

void main() {
  setUp(() => _sid = 1);

  group('ReadingMath', () {
    test('percentage and remaining pages', () {
      final b = _book(total: 200, page: 50);
      expect(b.progressFraction, 0.25);
      expect(b.progressPercent, 25);
      expect(b.remainingPages, 150);
    });

    test('a book with an unknown page count has no percentage', () {
      final b = _book(total: null, page: 50);
      expect(b.hasTotalPages, isFalse);
      expect(b.progressFraction, isNull);
      expect(b.progressPercent, isNull);
      expect(b.remainingPages, isNull);
    });

    test('a zero page count is treated as unknown', () {
      expect(ReadingMath.fraction(5, 0), isNull);
      expect(ReadingMath.remaining(5, 0), isNull);
    });

    test('percent rounds down so 99.6 percent is not shown as 100', () {
      expect(ReadingMath.percent(996, 1000), 99);
      expect(ReadingMath.percent(1000, 1000), 100);
    });

    test('progress never exceeds 100 percent or goes below zero remaining', () {
      expect(ReadingMath.fraction(300, 200), 1);
      expect(ReadingMath.remaining(300, 200), 0);
      expect(ReadingMath.remaining(0, 200), 200);
    });

    test('publication year is read from any date shape', () {
      expect(ReadingMath.yearOf('2011'), '2011');
      expect(ReadingMath.yearOf('2011-05'), '2011');
      expect(ReadingMath.yearOf('2011-05-03'), '2011');
      expect(ReadingMath.yearOf('n.d.'), isNull);
      expect(ReadingMath.yearOf(null), isNull);
    });

    test('the week starts on Monday', () {
      expect(
        ReadingMath.weekStart(DateTime(2025, 1, 15)),
        DateTime(2025, 1, 13),
      );
      expect(
        ReadingMath.weekStart(DateTime(2025, 1, 13)),
        DateTime(2025, 1, 13),
      );
      expect(
        ReadingMath.weekStart(DateTime(2025, 1, 19)),
        DateTime(2025, 1, 13),
      );
      expect(
        ReadingMath.weekStart(DateTime(2025, 1, 20)),
        DateTime(2025, 1, 20),
      );
    });
  });

  group('BookProgressRules.afterSession', () {
    test('starts a book that was not started', () {
      final u = BookProgressRules.afterSession(
        _book(),
        endPage: 30,
        day: DateTime(2025, 1, 15, 18),
      );
      expect(u.currentPage, 30);
      expect(u.status, BookStatus.reading);
      expect(u.startDate, _today);
      expect(u.completedDate, isNull);
    });

    test('resumes a paused book and keeps its start date', () {
      final u = BookProgressRules.afterSession(
        _book(page: 40, status: BookStatus.paused, start: DateTime(2025, 1, 2)),
        endPage: 60,
        day: _today,
      );
      expect(u.status, BookStatus.reading);
      expect(u.startDate, DateTime(2025, 1, 2));
    });

    test('reaching the last page completes the book', () {
      final u = BookProgressRules.afterSession(
        _book(
          page: 190,
          status: BookStatus.reading,
          start: DateTime(2025, 1, 2),
        ),
        endPage: 200,
        day: _today,
      );
      expect(u.status, BookStatus.completed);
      expect(u.completedDate, _today);
      expect(u.currentPage, 200);
    });

    test('an earlier-dated session never moves the current page back', () {
      final u = BookProgressRules.afterSession(
        _book(
          page: 120,
          status: BookStatus.reading,
          start: DateTime(2025, 1, 2),
        ),
        endPage: 50,
        day: DateTime(2025, 1, 5),
      );
      expect(u.currentPage, 120);
    });

    test('an earlier-dated session moves the start date back', () {
      final u = BookProgressRules.afterSession(
        _book(
          page: 20,
          status: BookStatus.reading,
          start: DateTime(2025, 1, 10),
        ),
        endPage: 30,
        day: DateTime(2025, 1, 5),
      );
      expect(u.startDate, DateTime(2025, 1, 5));
    });

    test('a book with no page count never completes automatically', () {
      final u = BookProgressRules.afterSession(
        _book(total: null),
        endPage: 5000,
        day: _today,
      );
      expect(u.status, BookStatus.reading);
      expect(u.currentPage, 5000);
      expect(u.completedDate, isNull);
    });

    test('a completed book stays completed on a re-read session', () {
      final u = BookProgressRules.afterSession(
        _book(
          page: 200,
          status: BookStatus.completed,
          start: DateTime(2025, 1, 2),
          completed: DateTime(2025, 1, 9),
        ),
        endPage: 30,
        day: _today,
      );
      expect(u.status, BookStatus.completed);
      expect(u.completedDate, DateTime(2025, 1, 9));
      expect(u.currentPage, 200);
    });
  });

  group('BookProgressRules.withPage', () {
    test('a first page starts the book', () {
      final u = BookProgressRules.withPage(_book(), 10, _today);
      expect(u.status, BookStatus.reading);
      expect(u.startDate, _today);
    });

    test('page zero on a book not started changes nothing else', () {
      final u = BookProgressRules.withPage(_book(), 0, _today);
      expect(u.status, BookStatus.notStarted);
      expect(u.startDate, isNull);
    });

    test('the last page completes, and lowering it reopens the book', () {
      final done = BookProgressRules.withPage(
        _book(
          page: 100,
          status: BookStatus.reading,
          start: DateTime(2025, 1, 2),
        ),
        200,
        _today,
      );
      expect(done.status, BookStatus.completed);
      expect(done.completedDate, _today);

      final reopened = BookProgressRules.withPage(
        _book(
          page: 200,
          status: BookStatus.completed,
          start: DateTime(2025, 1, 2),
          completed: _today,
        ),
        150,
        _today,
      );
      expect(reopened.status, BookStatus.reading);
      expect(reopened.completedDate, isNull);
    });

    test('a paused book stays paused', () {
      final u = BookProgressRules.withPage(
        _book(page: 10, status: BookStatus.paused),
        50,
        _today,
      );
      expect(u.status, BookStatus.paused);
    });

    test('a book with no page count completes only by status', () {
      final u = BookProgressRules.withPage(_book(total: null), 999, _today);
      expect(u.status, BookStatus.reading);
    });
  });

  group('BookProgressRules.withStatus', () {
    test('completing jumps to the last page when it is known', () {
      final u = BookProgressRules.withStatus(
        _book(
          page: 80,
          status: BookStatus.reading,
          start: DateTime(2025, 1, 2),
        ),
        BookStatus.completed,
        _today,
      );
      expect(u.currentPage, 200);
      expect(u.completedDate, _today);
      expect(u.startDate, DateTime(2025, 1, 2));
    });

    test('completing keeps the page when the count is unknown', () {
      final u = BookProgressRules.withStatus(
        _book(total: null, page: 80),
        BookStatus.completed,
        _today,
      );
      expect(u.currentPage, 80);
      expect(u.completedDate, _today);
    });

    test('leaving completed clears the completion date but keeps progress', () {
      final u = BookProgressRules.withStatus(
        _book(
          page: 200,
          status: BookStatus.completed,
          start: DateTime(2025, 1, 2),
          completed: DateTime(2025, 1, 9),
        ),
        BookStatus.reading,
        _today,
      );
      expect(u.completedDate, isNull);
      expect(u.currentPage, 200);
      expect(u.startDate, DateTime(2025, 1, 2));
    });

    test('pausing keeps everything', () {
      final u = BookProgressRules.withStatus(
        _book(
          page: 80,
          status: BookStatus.reading,
          start: DateTime(2025, 1, 2),
        ),
        BookStatus.paused,
        _today,
      );
      expect(u.currentPage, 80);
      expect(u.startDate, DateTime(2025, 1, 2));
    });
  });

  group('ReadingValidators', () {
    test('pages are whole numbers and checked against the total', () {
      expect(ReadingValidators.page('50', total: 200), isNull);
      expect(ReadingValidators.page('0', total: 200), isNull);
      expect(ReadingValidators.page('201', total: 200), isNotNull);
      expect(ReadingValidators.page('-5'), isNotNull);
      expect(ReadingValidators.page('1,000'), isNotNull);
      expect(ReadingValidators.page('12.5'), isNotNull);
      expect(ReadingValidators.page(''), isNotNull);
    });

    test('with an unknown total any sensible page is accepted', () {
      expect(ReadingValidators.page('5000'), isNull);
      expect(ReadingValidators.page('99999'), isNotNull);
    });

    test('total pages is optional but must be positive', () {
      expect(ReadingValidators.totalPages(''), isNull);
      expect(ReadingValidators.totalPages('320'), isNull);
      expect(ReadingValidators.totalPages('0'), isNotNull);
      expect(ReadingValidators.totalPages('abc'), isNotNull);
    });

    test('session ranges must move forward and stay inside the book', () {
      expect(ReadingValidators.sessionRange(10, 30, total: 200), isNull);
      expect(ReadingValidators.sessionRange(10, 10), isNotNull);
      expect(ReadingValidators.sessionRange(30, 10), isNotNull);
      expect(ReadingValidators.sessionRange(-1, 10), isNotNull);
      expect(ReadingValidators.sessionRange(10, 250, total: 200), isNotNull);
      expect(ReadingValidators.sessionRange(10, 250), isNull);
    });

    test('titles, ratings, durations and goals', () {
      expect(ReadingValidators.title('  '), isNotNull);
      expect(ReadingValidators.title('Test'), isNull);
      expect(ReadingValidators.rating(null), isNull);
      expect(ReadingValidators.rating(5), isNull);
      expect(ReadingValidators.rating(6), isNotNull);
      expect(ReadingValidators.duration(''), isNull);
      expect(ReadingValidators.duration('0'), isNotNull);
      expect(ReadingValidators.duration('45'), isNull);
      expect(ReadingValidators.goal(''), isNull);
      expect(ReadingValidators.goal('0'), isNotNull);
      expect(ReadingValidators.goal('20'), isNull);
    });

    test('future dates are rejected', () {
      expect(
        ReadingValidators.notDateInFuture(DateTime(2025, 1, 16), _today),
        isNotNull,
      );
      expect(ReadingValidators.notDateInFuture(_today, _today), isNull);
    });
  });

  group('ReadingStats', () {
    test('daily totals add each session once and sort newest first', () {
      final days = ReadingStats.dailyTotals([
        _session(DateTime(2025, 1, 14), 0, 10),
        _session(DateTime(2025, 1, 15), 0, 20),
        _session(DateTime(2025, 1, 15), 20, 35),
      ]);
      expect(days.map((d) => d.day), [
        DateTime(2025, 1, 15),
        DateTime(2025, 1, 14),
      ]);
      expect(days.first.pages, 35);
      expect(days.first.sessions, 2);
      expect(days.last.pages, 10);
    });

    test('today, this week and all-time totals', () {
      final s = ReadingStats.compute([
        _session(DateTime(2025, 1, 15), 0, 20), // Wed, today
        _session(DateTime(2025, 1, 13), 0, 15), // Mon
        _session(DateTime(2025, 1, 12), 0, 50), // Sun, previous week
        _session(DateTime(2025, 1, 1), 0, 5),
      ], today: _today);
      expect(s.pagesToday, 20);
      expect(s.pagesThisWeek, 35);
      expect(s.totalPages, 90);
      expect(s.totalSessions, 4);
    });

    test('no sessions gives zeros, not errors', () {
      final s = ReadingStats.compute(const [], today: _today);
      expect(s.pagesToday, 0);
      expect(s.totalPages, 0);
      expect(s.currentStreak, 0);
      expect(s.longestStreak, 0);
      expect(s.dailyFraction, isNull);
    });

    test('there are no goals unless set, so no completion is claimed', () {
      final s = ReadingStats.compute([_session(_today, 0, 100)], today: _today);
      expect(s.dailyFraction, isNull);
      expect(s.dailyGoalMet, isFalse);
      expect(s.weeklyGoalMet, isFalse);
    });

    test('daily and weekly goal completion', () {
      final sessions = [
        _session(DateTime(2025, 1, 15), 0, 20),
        _session(DateTime(2025, 1, 13), 0, 30),
      ];
      final partial = ReadingStats.compute(
        sessions,
        today: _today,
        goals: const ReadingGoals(dailyPages: 40, weeklyPages: 100),
      );
      expect(partial.dailyFraction, 0.5);
      expect(partial.dailyGoalMet, isFalse);
      expect(partial.weeklyFraction, 0.5);
      expect(partial.weeklyGoalMet, isFalse);

      final met = ReadingStats.compute(
        sessions,
        today: _today,
        goals: const ReadingGoals(dailyPages: 20, weeklyPages: 50),
      );
      expect(met.dailyGoalMet, isTrue);
      expect(met.weeklyGoalMet, isTrue);
      expect(met.dailyFraction, 1);
    });

    test('progress past the goal is capped at 100 percent', () {
      final s = ReadingStats.compute(
        [_session(_today, 0, 90)],
        today: _today,
        goals: const ReadingGoals(dailyPages: 30),
      );
      expect(s.dailyFraction, 1);
    });

    test('summaries cover an inclusive span', () {
      final sessions = [
        _session(DateTime(2025, 1, 1), 0, 10, minutes: 20),
        _session(DateTime(2025, 1, 1), 10, 15),
        _session(DateTime(2025, 1, 31), 0, 40, minutes: 30),
        _session(DateTime(2025, 2, 1), 0, 99),
      ];
      final s = ReadingStats.summarise(
        sessions,
        from: DateTime(2025, 1, 1),
        to: DateTime(2025, 1, 31),
      );
      expect(s.pages, 55);
      expect(s.sessions, 3);
      expect(s.daysRead, 2);
      expect(s.minutes, 50, reason: 'sessions without a duration add nothing');
    });

    test('per-book totals group deleted books by their logged title', () {
      final books = ReadingStats.byBook([
        _session(DateTime(2025, 1, 10), 0, 10, bookId: 1, title: 'A'),
        _session(DateTime(2025, 1, 12), 10, 30, bookId: 1, title: 'A'),
        _session(DateTime(2025, 1, 11), 0, 5, bookId: null, title: 'Gone'),
        _session(DateTime(2025, 1, 9), 0, 7, bookId: null, title: 'Gone'),
      ]);
      expect(books.map((b) => b.title), ['A', 'Gone']);
      expect(books.first.pages, 30);
      expect(books.first.sessions, 2);
      expect(books.last.pages, 12);
      expect(books.last.bookId, isNull);
    });
  });

  group('ReadingStreaks', () {
    Streaks streaks(List<DateTime> days) =>
        ReadingStreaks.compute(days, today: _today);

    test('no reading, no streak', () {
      final s = streaks(const []);
      expect(s.current, 0);
      expect(s.longest, 0);
    });

    test('consecutive days ending today', () {
      final s = streaks([
        DateTime(2025, 1, 15),
        DateTime(2025, 1, 14),
        DateTime(2025, 1, 13),
      ]);
      expect(s.current, 3);
      expect(s.longest, 3);
    });

    test('a streak is still alive if today has no reading yet', () {
      final s = streaks([DateTime(2025, 1, 14), DateTime(2025, 1, 13)]);
      expect(s.current, 2);
    });

    test('a missed day ends the current streak but not the longest', () {
      final s = streaks([DateTime(2025, 1, 12), DateTime(2025, 1, 11)]);
      expect(s.current, 0);
      expect(s.longest, 2);
    });

    test('the longest streak can be in the past', () {
      final s = streaks([
        DateTime(2025, 1, 1),
        DateTime(2025, 1, 2),
        DateTime(2025, 1, 3),
        DateTime(2025, 1, 4),
        DateTime(2025, 1, 10),
        DateTime(2025, 1, 15),
      ]);
      expect(s.longest, 4);
      expect(s.current, 1);
    });

    test('several sessions on one day count as one day', () {
      final s = streaks([
        DateTime(2025, 1, 15, 8),
        DateTime(2025, 1, 15, 21),
        DateTime(2025, 1, 14),
      ]);
      expect(s.current, 2);
      expect(s.longest, 2);
    });

    test('works across a month and a year boundary', () {
      final s = ReadingStreaks.compute([
        DateTime(2024, 12, 30),
        DateTime(2024, 12, 31),
        DateTime(2025, 1, 1),
      ], today: DateTime(2025, 1, 1));
      expect(s.current, 3);
    });

    test('stats ignore zero-page sessions for streaks', () {
      final s = ReadingStats.compute([_session(_today, 10, 10)], today: _today);
      expect(s.currentStreak, 0);
    });
  });

  group('BookQueryBuilder', () {
    test('plain keywords are passed through', () {
      expect(
        BookQueryBuilder.build('  dune   messiah ', SearchField.all),
        'dune messiah',
      );
    });

    test('title and author searches use field operators', () {
      expect(
        BookQueryBuilder.build('dune', SearchField.title),
        'intitle:"dune"',
      );
      expect(
        BookQueryBuilder.build('frank herbert', SearchField.author),
        'inauthor:"frank herbert"',
      );
    });

    test('an ISBN is recognised in All mode, with hyphens removed', () {
      expect(
        BookQueryBuilder.build('978-0-441-17271-9', SearchField.all),
        'isbn:9780441172719',
      );
      expect(
        BookQueryBuilder.build('0441172717', SearchField.all),
        'isbn:0441172717',
      );
      expect(
        BookQueryBuilder.build('043942089x', SearchField.all),
        'isbn:043942089X',
      );
    });

    test('ISBN mode always uses isbn:', () {
      expect(BookQueryBuilder.build('1234', SearchField.isbn), 'isbn:1234');
    });

    test('blank input and quotes are handled', () {
      expect(BookQueryBuilder.build('   ', SearchField.all), isNull);
      expect(BookQueryBuilder.build('"', SearchField.all), isNull);
      expect(
        BookQueryBuilder.build('say "hi"', SearchField.title),
        'intitle:"say hi"',
      );
    });
  });

  group('GoogleBooksParser', () {
    const full = '''
{
  "kind": "books#volumes",
  "totalItems": 321,
  "items": [
    {
      "kind": "books#volume",
      "id": "vol1",
      "volumeInfo": {
        "title": "Test Title",
        "subtitle": "A Subtitle",
        "authors": ["Ann Author", "Bob Writer"],
        "publisher": "Test Press",
        "publishedDate": "2011-05-03",
        "description": "<p>First <b>para</b> &amp; more.</p><p>Second.</p>",
        "industryIdentifiers": [
          {"type": "ISBN_10", "identifier": "0123456789"},
          {"type": "ISBN_13", "identifier": "9780123456786"}
        ],
        "pageCount": 320,
        "categories": ["Fiction", "Science Fiction"],
        "imageLinks": {
          "smallThumbnail": "http://books.example/small?id=vol1&zoom=5",
          "thumbnail": "http://books.example/thumb?id=vol1&zoom=1&edge=curl"
        },
        "language": "en",
        "previewLink": "http://books.example/preview?id=vol1",
        "infoLink": "https://books.example/info?id=vol1"
      }
    },
    {"id": "vol2", "volumeInfo": {"title": "Bare book"}},
    {"id": "vol3"},
    {"volumeInfo": {"title": "No id"}},
    "not a map"
  ]
}''';

    test('reads every documented field', () {
      final r = GoogleBooksParser.parseSearch(full);
      expect(r.totalItems, 321);
      final v = r.items.first;
      expect(v.volumeId, 'vol1');
      expect(v.title, 'Test Title');
      expect(v.subtitle, 'A Subtitle');
      expect(v.authors, ['Ann Author', 'Bob Writer']);
      expect(v.authorsText, 'Ann Author, Bob Writer');
      expect(v.publisher, 'Test Press');
      expect(v.publishedDate, '2011-05-03');
      expect(v.publishedYear, '2011');
      expect(v.isbn10, '0123456789');
      expect(v.isbn13, '9780123456786');
      expect(v.pageCount, 320);
      expect(v.categories, ['Fiction', 'Science Fiction']);
      expect(v.language, 'en');
      expect(v.previewLink, 'https://books.example/preview?id=vol1');
      expect(v.infoLink, 'https://books.example/info?id=vol1');
    });

    test('covers are upgraded to https and lose the page-curl edge', () {
      final v = GoogleBooksParser.parseSearch(full).items.first;
      expect(v.coverUrl, 'https://books.example/thumb?id=vol1&zoom=1');
    });

    test('simple HTML in descriptions becomes plain text', () {
      final v = GoogleBooksParser.parseSearch(full).items.first;
      expect(v.description, 'First para & more.\n\nSecond.');
    });

    test('missing metadata is tolerated, not invented', () {
      final items = GoogleBooksParser.parseSearch(full).items;
      expect(items.map((v) => v.volumeId), ['vol1', 'vol2', 'vol3']);
      final bare = items[1];
      expect(bare.title, 'Bare book');
      expect(bare.authors, isEmpty);
      expect(bare.authorsText, isNull);
      expect(bare.description, isNull);
      expect(bare.publisher, isNull);
      expect(bare.pageCount, isNull);
      expect(bare.isbn13, isNull);
      expect(bare.coverUrl, isNull);
      expect(bare.previewLink, isNull);
      expect(items[2].title, 'Untitled');
    });

    test('a page count of zero is unknown', () {
      final r = GoogleBooksParser.parseSearch(
        '{"items":[{"id":"x","volumeInfo":{"title":"T","pageCount":0}}]}',
      );
      expect(r.items.single.pageCount, isNull);
    });

    test('a response with no items is an empty result', () {
      final r = GoogleBooksParser.parseSearch(
        '{"kind":"books#volumes","totalItems":0}',
      );
      expect(r.items, isEmpty);
      expect(r.totalItems, 0);
    });

    test('wrong field types do not crash', () {
      final r = GoogleBooksParser.parseSearch(
        '{"totalItems":"many","items":[{"id":"x","volumeInfo":'
        '{"title":5,"authors":"one","pageCount":"12","imageLinks":[],'
        '"industryIdentifiers":[1,{"type":"ISBN_13"}]}}]}',
      );
      final v = r.items.single;
      expect(r.totalItems, 1);
      expect(v.title, 'Untitled');
      expect(v.authors, isEmpty);
      expect(v.pageCount, isNull);
      expect(v.coverUrl, isNull);
      expect(v.isbn13, isNull);
    });

    test('malformed bodies raise a clear failure', () {
      expect(
        () => GoogleBooksParser.parseSearch('<html>'),
        throwsA(
          isA<BookCatalogFailure>().having(
            (f) => f.kind,
            'kind',
            BookCatalogFailureKind.unexpected,
          ),
        ),
      );
      expect(
        () => GoogleBooksParser.parseSearch('[1,2]'),
        throwsA(isA<BookCatalogFailure>()),
      );
    });
  });

  group('BookDraft', () {
    test('a catalogue volume copies metadata and never supplies progress', () {
      const v = BookVolume(
        volumeId: 'vol1',
        title: 'Test Title',
        authors: ['Ann Author'],
        pageCount: 300,
        publisher: 'Test Press',
        publishedDate: '2011',
        isbn13: '9780123456786',
      );
      final d = BookDraft.fromVolume(v);
      expect(d.title, 'Test Title');
      expect(d.author, 'Ann Author');
      expect(d.totalPages, 300);
      expect(d.volumeId, 'vol1');
      expect(d.currentPage, 0);
      expect(d.status, BookStatus.notStarted);
      expect(d.notes, isNull);
      expect(d.rating, isNull);
      expect(d.isFavourite, isFalse);
    });
  });
}
