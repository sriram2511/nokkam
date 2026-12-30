import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nokkam/app.dart';
import 'package:nokkam/core/theme/app_theme.dart';
import 'package:nokkam/data/providers.dart';
import 'package:nokkam/domain/models/book.dart';
import 'package:nokkam/domain/models/meal.dart';
import 'package:nokkam/domain/models/nutrition.dart';
import 'package:nokkam/features/health/widgets/health_common.dart';
import 'package:nokkam/features/learning/book_details_page.dart';
import 'package:nokkam/features/learning/discover_page.dart';
import 'package:nokkam/features/learning/learning_page.dart';
import 'package:nokkam/features/learning/library_page.dart';
import 'package:nokkam/features/learning/reading_goals_page.dart';
import 'package:nokkam/features/learning/reading_history_page.dart';

import '../helpers/fakes.dart';

// Every title, author and number here is a made-up fixture. No test uses the
// network: Google Books is replaced by FakeBookCatalogRepository.

/// Wednesday 15 January 2025, 09:00 local time. The week starts Monday 13th.
final _now = DateTime(2025, 1, 15, 9);

PersonalBook _book(
  int id,
  String title, {
  BookStatus status = BookStatus.notStarted,
  int? total = 300,
  int current = 0,
  String? author = 'Test Author',
  String? volumeId,
  bool favourite = false,
  String? notes,
  int? rating,
  String? description,
}) => PersonalBook(
  id: id,
  title: title,
  author: author,
  totalPages: total,
  currentPage: current,
  status: status,
  volumeId: volumeId,
  isFavourite: favourite,
  notes: notes,
  rating: rating,
  description: description,
);

ReadingSession _session(
  int id,
  PersonalBook book,
  DateTime day,
  int from,
  int to, {
  int? minutes,
  String? notes,
}) => ReadingSession(
  id: id,
  bookId: book.id,
  bookTitle: book.title,
  date: day,
  startPage: from,
  endPage: to,
  durationMinutes: minutes,
  notes: notes,
);

BookVolume _volume(
  String id,
  String title, {
  List<String> authors = const ['Test Author'],
  String? date = '2020-05-01',
  int? pages = 200,
  String? publisher = 'Press One',
  String? description,
  String? isbn13,
  String? preview,
}) => BookVolume(
  volumeId: id,
  title: title,
  authors: authors,
  publishedDate: date,
  pageCount: pages,
  publisher: publisher,
  description: description,
  isbn13: isbn13,
  previewLink: preview,
);

BookSearchResult _result(
  List<BookVolume> items, {
  int? total,
  int start = 0,
  bool fromCache = false,
  BookCatalogFailure? fallback,
}) => BookSearchResult(
  query: 'q',
  startIndex: start,
  items: items,
  totalItems: total ?? items.length,
  fetchedAt: _now,
  fromCache: fromCache,
  offlineFallback: fallback,
);

class _Harness {
  _Harness({
    List<PersonalBook> books = const [],
    List<ReadingSession> sessions = const [],
    ReadingGoals goals = ReadingGoals.none,
  }) : store = FakeLearningStore(books: books, sessions: sessions) {
    this.books = FakeBookRepository(store);
    this.sessions = FakeReadingSessionRepository(store);
    this.goals = FakeReadingGoalRepository(goals);
  }

  final FakeLearningStore store;
  late final FakeBookRepository books;
  late final FakeReadingSessionRepository sessions;
  late final FakeReadingGoalRepository goals;
  final catalog = FakeBookCatalogRepository();
  final settings = FakeSettingsRepository();

  List<Override> get _overrides => [
    clockProvider.overrideWithValue(() => _now),
    bookRepositoryProvider.overrideWithValue(books),
    readingSessionRepositoryProvider.overrideWithValue(sessions),
    readingGoalRepositoryProvider.overrideWithValue(goals),
    bookCatalogRepositoryProvider.overrideWithValue(catalog),
    settingsRepositoryProvider.overrideWithValue(settings),
    nutritionRepositoryProvider.overrideWithValue(
      FakeNutritionRepository(
        const NutritionDailySummary.empty(),
        const [],
        NutritionTargetValues.none,
      ),
    ),
    habitRepositoryProvider.overrideWithValue(FakeHabitRepository()),
    priorityRepositoryProvider.overrideWithValue(FakePriorityRepository()),
    healthRepositoryProvider.overrideWithValue(FakeHealthRepository()),
    workoutRepositoryProvider.overrideWithValue(FakeWorkoutRepository()),
    screenTimeRepositoryProvider.overrideWithValue(FakeScreenTimeRepository()),
  ];

  void _size(WidgetTester tester, {Size size = const Size(900, 2600)}) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    ThemeMode mode = ThemeMode.light,
    Size size = const Size(900, 2600),
  }) async {
    _size(tester, size: size);
    await tester.pumpWidget(
      ProviderScope(
        overrides: _overrides,
        child: MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: mode,
          home: page,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpApp(WidgetTester tester) async {
    _size(tester);
    await tester.pumpWidget(
      ProviderScope(overrides: _overrides, child: const NokkamApp()),
    );
    await tester.pumpAndSettle();
  }

  PersonalBook book(int id) => store.books.value.firstWhere((b) => b.id == id);
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _tapText(WidgetTester tester, String text) =>
    _tap(tester, find.text(text).first);

Finder _field(String label) => find.widgetWithText(TextFormField, label);

Finder _tileValue(String label, String value) => find.descendant(
  of: find.widgetWithText(StatTile, label),
  matching: find.text(value),
);

Future<void> _search(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField).first, text);
  await tester.tap(find.byTooltip('Search'));
  await tester.pumpAndSettle();
}

void main() {
  final today = DateTime(2025, 1, 15);
  final yesterday = DateTime(2025, 1, 14);
  final monday = DateTime(2025, 1, 13);

  group('dashboard', () {
    testWidgets('empty state', (tester) async {
      await _Harness().pump(tester, const LearningPage());

      expect(find.text('Currently reading'), findsOneWidget);
      expect(
        find.text('Your library is empty. Add your first book.'),
        findsOneWidget,
      );
      expect(
        find.text('No reading logged yet. Tap + to log a session.'),
        findsOneWidget,
      );
      expect(find.text('0 pages read'), findsOneWidget);
      expect(find.text('No current streak'), findsOneWidget);
      expect(find.text('Set goals'), findsOneWidget);
      for (final t in [
        'My library',
        'Discover books',
        'Reading history',
        'Reading goals',
      ]) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
    });

    testWidgets('shows real counts, goal progress and streak', (tester) async {
      final a = _book(1, 'Alpha', status: BookStatus.reading, current: 120);
      final b = _book(2, 'Beta', status: BookStatus.completed, current: 300);
      final c = _book(3, 'Gamma');
      final d = _book(4, 'Delta', status: BookStatus.paused, current: 10);
      final h = _Harness(
        books: [a, b, c, d],
        sessions: [
          _session(1, a, today, 100, 120),
          _session(2, a, yesterday, 80, 100),
          _session(3, a, monday, 50, 80),
        ],
        goals: const ReadingGoals(dailyPages: 20, weeklyPages: 100),
      );
      await h.pump(tester, const LearningPage());

      expect(_tileValue('Reading', '1'), findsOneWidget);
      expect(_tileValue('Completed', '1'), findsOneWidget);
      expect(_tileValue('Not started', '1'), findsOneWidget);
      expect(_tileValue('In library', '4'), findsOneWidget);

      expect(find.text('20 pages read'), findsOneWidget);
      expect(find.text('Daily goal reached (20 pages)'), findsOneWidget);
      expect(find.text('This week: 70 of 100 pages'), findsOneWidget);
      expect(find.text('Streak: 3 days'), findsOneWidget);
      expect(find.text('Best 3'), findsOneWidget);

      // Only the book marked Reading is listed as currently reading.
      expect(find.text('120 of 300 pages · 40%'), findsOneWidget);
      expect(find.text('Recent activity'), findsOneWidget);
      expect(find.text('20 pages · Alpha'), findsNWidgets(2));
    });

    testWidgets('a book with no page count shows pages read only', (
      tester,
    ) async {
      final a = _book(
        1,
        'Alpha',
        status: BookStatus.reading,
        total: null,
        current: 42,
      );
      await _Harness(books: [a]).pump(tester, const LearningPage());
      expect(find.text('42 pages read'), findsOneWidget);
    });

    testWidgets('navigation tiles open their pages', (tester) async {
      final h = _Harness();
      await h.pump(tester, const LearningPage());
      for (final entry in {
        'My library': 'Your library is empty',
        'Discover books': 'Find your next book',
        'Reading history':
            'No reading logged yet. Tap + to log your first session.',
        'Reading goals': 'No goals set. Choose a daily or weekly page target.',
      }.entries) {
        await _tapText(tester, entry.key);
        expect(find.text(entry.value), findsOneWidget, reason: entry.key);
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
    });
  });

  group('library', () {
    final books = [
      _book(1, 'Alpha', status: BookStatus.reading, current: 50),
      _book(2, 'Beta', status: BookStatus.completed, current: 300),
      _book(3, 'Gamma', favourite: true),
    ];

    testWidgets('lists books and filters by status and favourite', (
      tester,
    ) async {
      await _Harness(books: books).pump(tester, const LibraryPage());
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Beta'), findsOneWidget);
      expect(find.text('Gamma'), findsOneWidget);

      await _tap(tester, find.widgetWithText(ChoiceChip, 'Completed'));
      expect(find.text('Beta'), findsOneWidget);
      expect(find.text('Alpha'), findsNothing);

      await _tap(tester, find.widgetWithText(ChoiceChip, 'Favourites'));
      expect(find.text('Gamma'), findsOneWidget);
      expect(find.text('Beta'), findsNothing);
    });

    testWidgets('searches titles and authors locally', (tester) async {
      await _Harness(
        books: [
          ...books,
          _book(4, 'Delta', author: 'Jane Writer'),
        ],
      ).pump(tester, const LibraryPage());

      await tester.enterText(find.byType(TextField), 'jane');
      await tester.pumpAndSettle();
      expect(find.text('Delta'), findsOneWidget);
      expect(find.text('Alpha'), findsNothing);

      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('No books match.'), findsOneWidget);
    });

    testWidgets('empty library offers manual add and discover', (tester) async {
      await _Harness().pump(tester, const LibraryPage());
      expect(find.text('Your library is empty'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Add a book'), findsOneWidget);
      expect(find.text('Discover books'), findsOneWidget);
    });

    testWidgets('adds a book by hand, with no network', (tester) async {
      final h = _Harness();
      await h.pump(tester, const LibraryPage());
      await _tap(tester, find.byTooltip('Add a book'));

      // An empty title is refused.
      await _tapText(tester, 'Add book');
      expect(find.text('Enter a title'), findsOneWidget);
      expect(h.store.books.value, isEmpty);

      await tester.enterText(_field('Title'), 'My Manual Book');
      await tester.enterText(_field('Author'), 'Me');
      await tester.enterText(_field('Total pages'), '250');
      await _tapText(tester, 'Add book');

      final added = h.store.books.value.single;
      expect(added.title, 'My Manual Book');
      expect(added.totalPages, 250);
      expect(added.volumeId, isNull);
      expect(find.text('My Manual Book'), findsOneWidget);
      expect(h.catalog.searches, isEmpty);
    });

    testWidgets('rejects letters in the page count', (tester) async {
      final h = _Harness();
      await h.pump(tester, const LibraryPage());
      await _tap(tester, find.byTooltip('Add a book'));
      await tester.enterText(_field('Title'), 'X');
      await tester.enterText(_field('Total pages'), '12a');
      await _tapText(tester, 'Add book');
      expect(find.text('Use digits only'), findsOneWidget);
      expect(h.store.books.value, isEmpty);
    });
  });

  group('book details', () {
    testWidgets('shows progress, remaining pages and dates', (tester) async {
      final a = _book(
        1,
        'Alpha',
        status: BookStatus.reading,
        current: 120,
        description: 'A short description.',
        notes: 'My notes here',
        rating: 4,
      );
      await _Harness(books: [a]).pump(tester, BookDetailsPage(bookId: 1));

      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Test Author'), findsOneWidget);
      expect(find.text('120 of 300 pages · 40%'), findsOneWidget);
      expect(find.text('180 pages left'), findsOneWidget);
      expect(find.text('My notes here'), findsOneWidget);
      expect(find.text('A short description.'), findsOneWidget);
      expect(find.text('Not yet'), findsOneWidget);
      expect(find.byIcon(Icons.star), findsNWidgets(4));
      expect(
        find.text('No sessions yet. Log reading to start a history.'),
        findsOneWidget,
      );
    });

    testWidgets('an unknown page count is handled', (tester) async {
      final a = _book(
        1,
        'Alpha',
        status: BookStatus.reading,
        total: null,
        current: 30,
      );
      final h = _Harness(books: [a]);
      await h.pump(tester, BookDetailsPage(bookId: 1));
      expect(find.text('30 pages read'), findsOneWidget);
      expect(
        find.text('Total pages not set. Edit the book to add it.'),
        findsOneWidget,
      );

      await _tapText(tester, 'Set page');
      await tester.enterText(_field('Current page'), '55');
      await _tapText(tester, 'Save page');
      expect(h.book(1).currentPage, 55);
    });

    testWidgets('set page validates against the total and keeps sessions', (
      tester,
    ) async {
      final a = _book(1, 'Alpha', status: BookStatus.reading, current: 100);
      final h = _Harness(
        books: [a],
        sessions: [_session(1, a, today, 80, 100)],
      );
      await h.pump(tester, BookDetailsPage(bookId: 1));

      await _tapText(tester, 'Set page');
      await tester.enterText(_field('Current page (of 300)'), '301');
      await _tapText(tester, 'Save page');
      expect(find.text('This book has 300 pages'), findsOneWidget);
      expect(h.book(1).currentPage, 100);

      await tester.enterText(_field('Current page (of 300)'), '-5');
      await _tapText(tester, 'Save page');
      expect(find.text('Use digits only'), findsOneWidget);

      await tester.enterText(_field('Current page (of 300)'), '40');
      await _tapText(tester, 'Save page');
      expect(h.book(1).currentPage, 40);
      expect(h.store.sessions.value, hasLength(1));
      expect(h.store.sessions.value.single.pagesRead, 20);
    });

    testWidgets('logs a session, updating the page and history', (
      tester,
    ) async {
      final a = _book(1, 'Alpha', status: BookStatus.reading, current: 100);
      final h = _Harness(books: [a]);
      await h.pump(tester, BookDetailsPage(bookId: 1));

      await _tap(tester, find.widgetWithText(FilledButton, 'Log reading'));
      // The sheet starts at the book's current page.
      expect(find.text('Alpha has 300 pages.'), findsOneWidget);
      expect(
        tester.widget<TextFormField>(_field('From page')).controller!.text,
        '100',
      );

      await tester.enterText(_field('To page'), '130');
      await tester.enterText(_field('Minutes (optional)'), '25');
      await _tap(tester, find.widgetWithText(FilledButton, 'Log reading').last);

      expect(h.book(1).currentPage, 130);
      final s = h.store.sessions.value.single;
      expect(s.pagesRead, 30);
      expect(s.durationMinutes, 25);
      expect(find.textContaining('30 pages'), findsWidgets);
    });

    testWidgets('refuses a bad page range and a clashing session', (
      tester,
    ) async {
      final a = _book(1, 'Alpha', status: BookStatus.reading, current: 110);
      final h = _Harness(
        books: [a],
        sessions: [_session(1, a, today, 90, 110)],
      );
      await h.pump(tester, BookDetailsPage(bookId: 1));
      await _tap(tester, find.widgetWithText(FilledButton, 'Log reading'));
      final submit = find.widgetWithText(FilledButton, 'Log reading').last;

      await tester.enterText(_field('From page'), '110');
      await tester.enterText(_field('To page'), '100');
      await _tap(tester, submit);
      expect(
        find.text('The end page must be after the start page'),
        findsOneWidget,
      );

      await tester.enterText(_field('To page'), '400');
      await _tap(tester, submit);
      expect(find.text('This book has 300 pages'), findsOneWidget);

      // Overlaps pages 90 to 110, already logged today.
      await tester.enterText(_field('From page'), '100');
      await tester.enterText(_field('To page'), '120');
      await _tap(tester, submit);
      expect(find.textContaining('are already logged'), findsOneWidget);
      expect(h.store.sessions.value, hasLength(1));
    });

    testWidgets('editing a session keeps the current page', (tester) async {
      final a = _book(1, 'Alpha', status: BookStatus.reading, current: 120);
      final h = _Harness(
        books: [a],
        sessions: [_session(1, a, today, 100, 120, minutes: 10)],
      );
      await h.pump(tester, BookDetailsPage(bookId: 1));

      await _tap(tester, find.byTooltip('Session options'));
      await _tapText(tester, 'Edit');
      await tester.enterText(_field('To page'), '115');
      await _tapText(tester, 'Save session');

      expect(h.store.sessions.value.single.endPage, 115);
      expect(h.book(1).currentPage, 120);
    });

    testWidgets('deleting a session asks first and keeps the page', (
      tester,
    ) async {
      final a = _book(1, 'Alpha', status: BookStatus.reading, current: 120);
      final h = _Harness(
        books: [a],
        sessions: [_session(1, a, today, 100, 120)],
      );
      await h.pump(tester, BookDetailsPage(bookId: 1));

      await _tap(tester, find.byTooltip('Session options'));
      await _tapText(tester, 'Delete');
      expect(find.text('Delete this session?'), findsOneWidget);
      await _tapText(tester, 'Cancel');
      expect(h.store.sessions.value, hasLength(1));

      await _tap(tester, find.byTooltip('Session options'));
      await _tapText(tester, 'Delete');
      await _tap(tester, find.widgetWithText(TextButton, 'Delete'));
      expect(h.store.sessions.value, isEmpty);
      expect(h.book(1).currentPage, 120);
    });

    testWidgets('changes status, favourite and rating', (tester) async {
      final h = _Harness(books: [_book(1, 'Alpha')]);
      await h.pump(tester, BookDetailsPage(bookId: 1));

      await _tap(tester, find.widgetWithText(ChoiceChip, 'Paused'));
      expect(h.book(1).status, BookStatus.paused);

      await _tap(tester, find.byTooltip('Add to favourites'));
      expect(h.book(1).isFavourite, isTrue);

      await _tap(tester, find.byTooltip('4 stars'));
      expect(h.book(1).rating, 4);
      await _tap(tester, find.byTooltip('4 stars'));
      expect(h.book(1).rating, isNull);
    });

    testWidgets('saves notes without touching progress', (tester) async {
      final a = _book(1, 'Alpha', status: BookStatus.reading, current: 77);
      final h = _Harness(books: [a]);
      await h.pump(tester, BookDetailsPage(bookId: 1));

      await _tapText(tester, 'Add');
      await tester.enterText(find.byType(TextField).last, 'Great chapter 3');
      await _tapText(tester, 'Save notes');
      expect(h.book(1).notes, 'Great chapter 3');
      expect(h.book(1).currentPage, 77);
      expect(h.book(1).status, BookStatus.reading);
    });

    testWidgets('editing keeps personal data', (tester) async {
      final a = _book(
        1,
        'Alpha',
        status: BookStatus.reading,
        current: 77,
        notes: 'keep me',
        rating: 5,
        volumeId: 'vol1',
      );
      final h = _Harness(books: [a]);
      await h.pump(tester, BookDetailsPage(bookId: 1));

      await _tap(tester, find.byTooltip('More'));
      await _tap(tester, find.text('Edit').last);
      await tester.enterText(_field('Title'), 'Alpha Revised');
      await _tapText(tester, 'Save changes');

      final b = h.book(1);
      expect(b.title, 'Alpha Revised');
      expect(b.currentPage, 77);
      expect(b.notes, 'keep me');
      expect(b.rating, 5);
      expect(b.volumeId, 'vol1');
      expect(b.status, BookStatus.reading);
    });

    testWidgets('cannot set total pages below the current page', (
      tester,
    ) async {
      final a = _book(1, 'Alpha', status: BookStatus.reading, current: 120);
      final h = _Harness(books: [a]);
      await h.pump(tester, BookDetailsPage(bookId: 1));
      await _tap(tester, find.byTooltip('More'));
      await _tap(tester, find.text('Edit').last);
      await tester.enterText(_field('Total pages'), '50');
      await _tapText(tester, 'Save changes');
      expect(find.textContaining('You are on page 120'), findsOneWidget);
      expect(h.book(1).totalPages, 300);
    });

    testWidgets('deleting a book confirms and keeps the history', (
      tester,
    ) async {
      final a = _book(1, 'Alpha', status: BookStatus.reading, current: 120);
      final h = _Harness(
        books: [a],
        sessions: [_session(1, a, today, 100, 120)],
      );
      await h.pump(tester, BookDetailsPage(bookId: 1));

      await _tap(tester, find.byTooltip('More'));
      await _tapText(tester, 'Delete');
      expect(find.text('Delete this book?'), findsOneWidget);
      expect(find.textContaining('Your reading history stays'), findsOneWidget);

      await _tapText(tester, 'Cancel');
      expect(h.store.books.value, hasLength(1));

      await _tap(tester, find.byTooltip('More'));
      await _tapText(tester, 'Delete');
      await _tap(tester, find.widgetWithText(TextButton, 'Delete'));
      expect(h.store.books.value, isEmpty);
      expect(h.store.sessions.value, hasLength(1));
    });
  });

  group('log reading from the dashboard', () {
    testWidgets('with no books it asks you to add one', (tester) async {
      await _Harness().pump(tester, const LearningPage());
      await _tap(tester, find.byTooltip('Log reading'));
      expect(
        find.text('Add a book to your library first, then log your reading.'),
        findsOneWidget,
      );
    });

    testWidgets('picks a book and logs', (tester) async {
      final a = _book(1, 'Alpha', status: BookStatus.reading, current: 10);
      final h = _Harness(
        books: [
          a,
          _book(2, 'Beta', status: BookStatus.completed),
        ],
      );
      await h.pump(tester, const LearningPage());
      await _tap(tester, find.byTooltip('Log reading'));

      await _tap(tester, find.byType(DropdownButtonFormField<int>));
      // Completed books are not offered.
      expect(find.text('Beta'), findsNothing);
      await _tap(tester, find.text('Alpha').last);
      expect(
        tester.widget<TextFormField>(_field('From page')).controller!.text,
        '10',
      );
      await tester.enterText(_field('To page'), '20');
      await _tap(tester, find.widgetWithText(FilledButton, 'Log reading').last);
      expect(h.store.sessions.value.single.pagesRead, 10);
      expect(h.book(1).currentPage, 20);
    });
  });

  group('history', () {
    PersonalBook a = _book(1, 'Alpha');
    PersonalBook b = _book(2, 'Beta');
    late List<ReadingSession> sessions;
    setUp(() {
      a = _book(1, 'Alpha', status: BookStatus.reading, current: 120);
      b = _book(2, 'Beta', status: BookStatus.reading, current: 40);
      sessions = [
        _session(1, a, today, 100, 120),
        _session(2, b, today, 30, 40, minutes: 15),
        _session(3, a, yesterday, 80, 100),
        _session(4, a, monday, 50, 80),
        // Last week, and a different month.
        _session(5, a, DateTime(2025, 1, 8), 40, 50),
        _session(6, a, DateTime(2024, 12, 20), 10, 40),
      ];
    });

    testWidgets('days, books and weekly and monthly summaries', (tester) async {
      final h = _Harness(books: [a, b], sessions: sessions);
      await h.pump(tester, const ReadingHistoryPage());

      // Days: pages per day.
      expect(find.text('Today · Wednesday, 15 January'), findsOneWidget);
      expect(find.text('30 pages'), findsWidgets);

      await _tapText(tester, 'Books');
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Beta'), findsOneWidget);
      expect(find.text('5 sessions · last read Today'), findsOneWidget);

      await _tapText(tester, 'Summary');
      Finder card(String title, String value) => find.descendant(
        of: find.widgetWithText(HealthCard, title),
        matching: find.text(value),
      );
      // This week (Mon 13th to today): 30 + 20 + 30 = 80.
      expect(card('This week', '80'), findsOneWidget);
      // Last week: 10 pages from the 8th.
      expect(card('Last week', '10'), findsOneWidget);
      // This month: 80 + 10 = 90. Last month: 30.
      expect(card('This month', '90'), findsOneWidget);
      expect(card('Last month', '30'), findsOneWidget);
      // All time: 120 pages in 6 sessions.
      expect(card('All time', '120'), findsOneWidget);
      expect(card('All time', '6'), findsOneWidget);
    });

    testWidgets('history of a deleted book is still listed', (tester) async {
      final orphan = ReadingSession(
        id: 9,
        bookId: null,
        bookTitle: 'Removed Book',
        date: today,
        startPage: 0,
        endPage: 12,
      );
      await _Harness(sessions: [orphan])
          .pump(tester, const ReadingHistoryPage());
      expect(find.text('12 pages · Removed Book'), findsOneWidget);
      await _tapText(tester, 'Books');
      expect(find.textContaining('removed from library'), findsOneWidget);
    });
  });

  group('goals', () {
    testWidgets('start empty, then are set and shown', (tester) async {
      final a = _book(1, 'Alpha', status: BookStatus.reading, current: 20);
      final h = _Harness(books: [a], sessions: [_session(1, a, today, 0, 20)]);
      await h.pump(tester, const ReadingGoalsPage());

      expect(
        find.text('No goals set. Choose a daily or weekly page target.'),
        findsOneWidget,
      );
      expect(find.text('Today'), findsNothing);

      await _tapText(tester, 'Set goals');
      await tester.enterText(_field('Pages per day'), '25');
      await tester.enterText(_field('Pages per week'), '100');
      await _tapText(tester, 'Save goals');

      expect(h.goals.goals.dailyPages, 25);
      expect(find.text('20 of 25 pages'), findsOneWidget);
      expect(find.text('5 pages to go'), findsOneWidget);
      expect(find.text('20 of 100 pages'), findsOneWidget);
    });

    testWidgets('validates and can clear a goal', (tester) async {
      final h = _Harness(goals: const ReadingGoals(dailyPages: 10));
      await h.pump(tester, const ReadingGoalsPage());
      await _tapText(tester, 'Edit');
      await tester.enterText(_field('Pages per day'), '0');
      await _tapText(tester, 'Save goals');
      expect(find.text('Enter 1 to 5,000 pages'), findsOneWidget);

      await tester.enterText(_field('Pages per day'), '');
      await _tapText(tester, 'Save goals');
      expect(h.goals.goals.hasAny, isFalse);
    });

    testWidgets('streaks come from sessions and ignore goals', (tester) async {
      final a = _book(1, 'Alpha');
      await _Harness(
        books: [a],
        sessions: [
          _session(1, a, DateTime(2025, 1, 10), 0, 5),
          _session(2, a, DateTime(2025, 1, 11), 5, 10),
          _session(3, a, DateTime(2025, 1, 12), 10, 15),
          // 13th is missed.
          _session(4, a, yesterday, 15, 20),
          _session(5, a, today, 20, 25),
        ],
      ).pump(tester, const ReadingGoalsPage());
      expect(_tileValue('Current', '2'), findsOneWidget);
      expect(_tileValue('Longest', '3'), findsOneWidget);
    });
  });

  group('discover', () {
    testWidgets('shows results with the available details', (tester) async {
      final h = _Harness();
      h.catalog.queueResult(
        _result([
          _volume('v1', 'Alpha Book'),
          _volume(
            'v2',
            'Bare Book',
            authors: [],
            date: null,
            pages: null,
            publisher: null,
          ),
        ]),
      );
      await h.pump(tester, const DiscoverPage());
      expect(find.text('Find your next book'), findsOneWidget);

      await _search(tester, 'alpha');
      expect(h.catalog.searches.single.query, 'alpha');
      expect(find.text('Alpha Book'), findsOneWidget);
      expect(find.text('Test Author'), findsOneWidget);
      expect(find.text('2020 · 200 pages · Press One'), findsOneWidget);
      // Missing metadata does not break the tile.
      expect(find.text('Bare Book'), findsOneWidget);
      expect(find.text('Unknown author'), findsOneWidget);
      expect(find.text('End of results · 2 shown'), findsOneWidget);
    });

    testWidgets('search type builds the right query', (tester) async {
      final h = _Harness();
      h.catalog.queueResult(_result([_volume('v1', 'Alpha')]));
      await h.pump(tester, const DiscoverPage());
      await _tap(tester, find.widgetWithText(ChoiceChip, 'Title'));
      await _search(tester, 'dune');
      expect(h.catalog.searches.single.query, 'intitle:"dune"');
    });

    testWidgets('a blank search sends nothing', (tester) async {
      final h = _Harness();
      await h.pump(tester, const DiscoverPage());
      await _search(tester, '   ');
      expect(h.catalog.searches, isEmpty);
      expect(find.text('Find your next book'), findsOneWidget);
    });

    testWidgets('adds a result to the library without touching progress', (
      tester,
    ) async {
      final h = _Harness();
      h.catalog.queueResult(_result([_volume('v1', 'Alpha Book')]));
      await h.pump(tester, const DiscoverPage());
      await _search(tester, 'alpha');

      await _tapText(tester, 'Add');
      final added = h.store.books.value.single;
      expect(added.volumeId, 'v1');
      expect(added.title, 'Alpha Book');
      expect(added.totalPages, 200);
      expect(added.currentPage, 0);
      expect(added.status, BookStatus.notStarted);
      expect(find.text('Added "Alpha Book" to your library'), findsOneWidget);
      expect(find.text('In library'), findsOneWidget);
    });

    testWidgets('a book already in the library cannot be added again', (
      tester,
    ) async {
      final h = _Harness(books: [_book(1, 'Alpha Book', volumeId: 'v1')]);
      h.catalog.queueResult(_result([_volume('v1', 'Alpha Book')]));
      await h.pump(tester, const DiscoverPage());
      await _search(tester, 'alpha');
      expect(find.text('In library'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Add'), findsNothing);
    });

    testWidgets('a matching ISBN also counts as in the library', (
      tester,
    ) async {
      final existing = PersonalBook(
        id: 1,
        title: 'Same book, other edition',
        isbn13: '9780000000001',
      );
      final h = _Harness(books: [existing]);
      h.catalog.queueResult(
        _result([_volume('other', 'Alpha Book', isbn13: '9780000000001')]),
      );
      await h.pump(tester, const DiscoverPage());
      await _search(tester, 'alpha');
      expect(find.text('In library'), findsOneWidget);
    });

    testWidgets('more info shows extra details and can add', (tester) async {
      final h = _Harness();
      h.catalog.queueResult(
        _result([
          _volume(
            'v1',
            'Alpha Book',
            description: 'A long description.',
            isbn13: '9780000000001',
            preview: 'https://books.example/preview',
          ),
        ]),
      );
      await h.pump(tester, const DiscoverPage());
      await _search(tester, 'alpha');

      await _tapText(tester, 'More info');
      expect(find.text('ISBN-13'), findsOneWidget);
      expect(find.text('9780000000001'), findsOneWidget);
      expect(find.text('A long description.'), findsOneWidget);
      expect(find.text('https://books.example/preview'), findsOneWidget);

      await _tapText(tester, 'Add to library');
      expect(h.store.books.value.single.title, 'Alpha Book');
    });

    testWidgets('empty results suggest manual add', (tester) async {
      final h = _Harness();
      h.catalog.queueResult(_result(const []));
      await h.pump(tester, const DiscoverPage());
      await _search(tester, 'nothing');
      expect(find.text('No books found'), findsOneWidget);
      expect(find.text('Add a book manually'), findsOneWidget);
    });

    testWidgets('offline keeps manual add available', (tester) async {
      final h = _Harness();
      h.catalog.queueFailure(
        const BookCatalogFailure(BookCatalogFailureKind.offline),
      );
      await h.pump(tester, const DiscoverPage());
      await _search(tester, 'alpha');
      expect(find.text("You're offline"), findsOneWidget);

      await _tapText(tester, 'Add a book manually');
      await tester.enterText(_field('Title'), 'Offline Book');
      await _tapText(tester, 'Add book');
      expect(h.store.books.value.single.title, 'Offline Book');
    });

    testWidgets('a rate limit points to the API key, which can be saved', (
      tester,
    ) async {
      final h = _Harness();
      h.catalog.queueFailure(
        const BookCatalogFailure(BookCatalogFailureKind.rateLimited),
      );
      await h.pump(tester, const DiscoverPage());
      await _search(tester, 'alpha');
      expect(find.text('Search limit reached'), findsOneWidget);

      await _tapText(tester, 'Set API key');
      expect(find.text('Google Books API key'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '  my-test-key ');
      await _tapText(tester, 'Save key');
      expect(h.settings.currentBooksKey, 'my-test-key');
    });

    testWidgets('a rejected key says so and the key can be removed', (
      tester,
    ) async {
      final h = _Harness();
      await h.settings.setBooksApiKey('old-key');
      h.catalog.queueFailure(
        const BookCatalogFailure(BookCatalogFailureKind.badKey),
      );
      await h.pump(tester, const DiscoverPage());
      await _search(tester, 'alpha');
      expect(find.text('API key problem'), findsOneWidget);

      await _tapText(tester, 'Set API key');
      await _tapText(tester, 'Remove saved key');
      expect(h.settings.currentBooksKey, isNull);
    });

    testWidgets('saved results are labelled when offline', (tester) async {
      final h = _Harness();
      h.catalog.queueResult(
        _result(
          [_volume('v1', 'Alpha Book')],
          fromCache: true,
          fallback: const BookCatalogFailure(BookCatalogFailureKind.offline),
        ),
      );
      await h.pump(tester, const DiscoverPage());
      await _search(tester, 'alpha');
      expect(
        find.text("You're offline. Showing results saved earlier."),
        findsOneWidget,
      );
      expect(find.text('Alpha Book'), findsOneWidget);
    });

    testWidgets('Refresh asks again, skipping the saved copy', (tester) async {
      final h = _Harness();
      h.catalog.queueResult(
        _result([_volume('v1', 'Alpha Book')], fromCache: true),
      );
      h.catalog.queueResult(_result([_volume('v1', 'Alpha Book Updated')]));
      await h.pump(tester, const DiscoverPage());
      await _search(tester, 'alpha');
      expect(
        find.text('Showing results saved on this device.'),
        findsOneWidget,
      );
      await _tapText(tester, 'Refresh');
      expect(h.catalog.searches.last.force, isTrue);
      expect(find.text('Alpha Book Updated'), findsOneWidget);
    });

    testWidgets('loads more results and stops at the end', (tester) async {
      final h = _Harness();
      h.catalog.queueResult(
        _result([_volume('v1', 'Alpha'), _volume('v2', 'Beta')], total: 3),
      );
      h.catalog.queueResult(
        _result([_volume('v3', 'Gamma')], total: 3, start: 2),
      );
      await h.pump(tester, const DiscoverPage());
      await _search(tester, 'greek');
      expect(find.text('Gamma'), findsNothing);

      await _tapText(tester, 'Load more');
      expect(h.catalog.searches.last.startIndex, 2);
      expect(find.text('Gamma'), findsOneWidget);
      expect(find.text('Load more'), findsNothing);
      expect(find.text('End of results · 3 shown'), findsOneWidget);
    });

    testWidgets('a failure while loading more keeps earlier results', (
      tester,
    ) async {
      final h = _Harness();
      h.catalog.queueResult(_result([_volume('v1', 'Alpha')], total: 5));
      h.catalog.queueFailure(
        const BookCatalogFailure(BookCatalogFailureKind.offline),
      );
      await h.pump(tester, const DiscoverPage());
      await _search(tester, 'greek');
      await _tapText(tester, 'Load more');
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.textContaining("Couldn't connect"), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });
  });

  group('app integration', () {
    testWidgets('the drawer opens Learning', (tester) async {
      await _Harness().pumpApp(tester);
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Learning'));
      await tester.pumpAndSettle();
      expect(find.text('Currently reading'), findsOneWidget);
    });

    testWidgets('the quick action opens the log reading sheet', (tester) async {
      final h = _Harness(
        books: [_book(1, 'Alpha', status: BookStatus.reading, current: 5)],
      );
      await h.pumpApp(tester);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Update reading progress'));
      await tester.pumpAndSettle();
      expect(find.text('From page'), findsOneWidget);
      expect(find.text('To page'), findsOneWidget);
    });
  });

  group('themes and layout', () {
    PersonalBook reading() => _book(
      1,
      'A rather long book title that has to wrap across several lines',
      status: BookStatus.reading,
      current: 120,
      author: 'An Author With A Fairly Long Name',
      notes: 'Notes',
      description: 'x' * 400,
    );

    Future<void> everyPage(
      WidgetTester tester,
      ThemeMode mode, {
      Size size = const Size(900, 2600),
    }) async {
      final r = reading();
      final h = _Harness(
        books: [
          r,
          _book(2, 'Done', status: BookStatus.completed, current: 300),
        ],
        sessions: [
          _session(1, r, today, 100, 120, minutes: 20, notes: 'A note'),
          _session(2, r, yesterday, 80, 100),
        ],
        goals: const ReadingGoals(dailyPages: 20, weeklyPages: 100),
      );
      h.catalog.queueResult(
        _result([
          _volume(
            'v1',
            'A very long search result title that should wrap onto lines',
            authors: ['First Author', 'Second Author'],
            publisher: 'A publisher with a long name',
          ),
        ]),
      );
      final pages = <Widget>[
        const LearningPage(),
        const LibraryPage(),
        BookDetailsPage(bookId: 1),
        const ReadingHistoryPage(),
        const ReadingGoalsPage(),
        const DiscoverPage(),
      ];
      for (final page in pages) {
        await h.pump(tester, page, mode: mode, size: size);
        if (page is DiscoverPage) await _search(tester, 'long');
        expect(tester.takeException(), isNull, reason: '${page.runtimeType}');
      }
    }

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('every page renders in $mode', (tester) async {
        await everyPage(tester, mode);
      });
    }

    testWidgets('fits a narrow phone with large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await everyPage(tester, ThemeMode.light, size: const Size(360, 740));
    });

    testWidgets('sheets fit a narrow phone with large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final h = _Harness(books: [reading()]);
      await h.pump(tester, const LearningPage(), size: const Size(360, 740));
      await _tap(tester, find.byTooltip('Log reading'));
      expect(tester.takeException(), isNull);
    });
  });
}
