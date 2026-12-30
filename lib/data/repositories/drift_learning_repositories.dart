import 'package:drift/drift.dart';

import '../../core/utils/date_utils.dart';
import '../../domain/models/book.dart';
import '../../domain/repositories/repositories.dart';
import '../../domain/services/reading_rules.dart';
import '../database/app_database.dart';

String? _blankToNull(String? s) {
  final t = s?.trim();
  return t == null || t.isEmpty ? null : t;
}

PersonalBook _toBook(PersonalBookRow r) => PersonalBook(
  id: r.id,
  title: r.title,
  author: r.author,
  totalPages: r.totalPages,
  currentPage: r.currentPage,
  startDate: parseDayKey(r.startDate),
  completedDate: parseDayKey(r.completedDate),
  status: BookStatus.fromName(r.status),
  coverUrl: r.coverUrl,
  description: r.description,
  publisher: r.publisher,
  publishedDate: r.publishedDate,
  isbn10: r.isbn10,
  isbn13: r.isbn13,
  notes: r.notes,
  rating: r.rating,
  isFavourite: r.isFavourite,
  volumeId: r.volumeId,
);

class DriftBookRepository implements BookRepository {
  DriftBookRepository(this._db);
  final AppDatabase _db;

  PersonalBooksCompanion _companion(BookDraft d) => PersonalBooksCompanion(
    title: Value(d.title.trim()),
    author: Value(_blankToNull(d.author)),
    totalPages: Value(d.totalPages),
    currentPage: Value(d.currentPage),
    startDate: Value(d.startDate == null ? null : dayKey(d.startDate!)),
    completedDate: Value(
      d.completedDate == null ? null : dayKey(d.completedDate!),
    ),
    status: Value(d.status.name),
    coverUrl: Value(_blankToNull(d.coverUrl)),
    description: Value(_blankToNull(d.description)),
    publisher: Value(_blankToNull(d.publisher)),
    publishedDate: Value(_blankToNull(d.publishedDate)),
    isbn10: Value(_blankToNull(d.isbn10)),
    isbn13: Value(_blankToNull(d.isbn13)),
    notes: Value(_blankToNull(d.notes)),
    rating: Value(d.rating),
    isFavourite: Value(d.isFavourite),
    volumeId: Value(_blankToNull(d.volumeId)),
    updatedAt: Value(DateTime.now()),
  );

  @override
  Stream<List<PersonalBook>> watchBooks() {
    final q = _db.select(_db.personalBooks)
      ..orderBy([(b) => OrderingTerm.asc(b.title.lower())]);
    return q.watch().map((rows) => rows.map(_toBook).toList());
  }

  @override
  Stream<PersonalBook?> watchBook(int id) {
    final q = _db.select(_db.personalBooks)..where((b) => b.id.equals(id));
    return q.watchSingleOrNull().map((r) => r == null ? null : _toBook(r));
  }

  @override
  Future<PersonalBook?> getBook(int id) async {
    final r = await (_db.select(
      _db.personalBooks,
    )..where((b) => b.id.equals(id))).getSingleOrNull();
    return r == null ? null : _toBook(r);
  }

  @override
  Future<PersonalBook?> findDuplicate({
    String? volumeId,
    String? isbn10,
    String? isbn13,
  }) async {
    final vol = _blankToNull(volumeId);
    final isbns = {
      if (_blankToNull(isbn10) != null) _blankToNull(isbn10)!,
      if (_blankToNull(isbn13) != null) _blankToNull(isbn13)!,
    };
    if (vol == null && isbns.isEmpty) return null;
    final q = _db.select(_db.personalBooks)
      ..where((b) {
        Expression<bool> any = const Constant(false);
        if (vol != null) any = any | b.volumeId.equals(vol);
        if (isbns.isNotEmpty) {
          any = any | b.isbn10.isIn(isbns) | b.isbn13.isIn(isbns);
        }
        return any;
      })
      ..limit(1);
    final r = await q.getSingleOrNull();
    return r == null ? null : _toBook(r);
  }

  @override
  Future<AddBookResult> addBook(BookDraft draft) {
    return _db.transaction(() async {
      final dup = await findDuplicate(
        volumeId: draft.volumeId,
        isbn10: draft.isbn10,
        isbn13: draft.isbn13,
      );
      if (dup != null) return AddBookResult.duplicate(dup);
      final id = await _db.into(_db.personalBooks).insert(_companion(draft));
      return AddBookResult.added(id);
    });
  }

  @override
  Future<void> updateBook(int id, BookDraft draft) async {
    await (_db.update(
      _db.personalBooks,
    )..where((b) => b.id.equals(id))).write(_companion(draft));
  }

  @override
  Future<void> deleteBook(int id) async {
    await (_db.delete(_db.personalBooks)..where((b) => b.id.equals(id))).go();
  }

  @override
  Future<void> setFavourite(int id, bool value) async {
    await (_db.update(_db.personalBooks)..where((b) => b.id.equals(id))).write(
      PersonalBooksCompanion(
        isFavourite: Value(value),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> _applyProgress(int id, BookProgressUpdate u) async {
    await (_db.update(_db.personalBooks)..where((b) => b.id.equals(id))).write(
      PersonalBooksCompanion(
        currentPage: Value(u.currentPage),
        status: Value(u.status.name),
        startDate: Value(u.startDate == null ? null : dayKey(u.startDate!)),
        completedDate: Value(
          u.completedDate == null ? null : dayKey(u.completedDate!),
        ),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  @override
  Future<void> setStatus(int id, BookStatus status, {required DateTime today}) {
    return _db.transaction(() async {
      final book = await getBook(id);
      if (book == null) throw const BookNotFound();
      await _applyProgress(
        id,
        BookProgressRules.withStatus(book, status, today),
      );
    });
  }

  @override
  Future<void> setCurrentPage(int id, int page, {required DateTime today}) {
    return _db.transaction(() async {
      final book = await getBook(id);
      if (book == null) throw const BookNotFound();
      if (page < 0 || (book.hasTotalPages && page > book.totalPages!)) {
        throw ArgumentError.value(page, 'page', 'outside the book');
      }
      await _applyProgress(id, BookProgressRules.withPage(book, page, today));
    });
  }
}

class DriftReadingSessionRepository implements ReadingSessionRepository {
  DriftReadingSessionRepository(this._db);
  final AppDatabase _db;

  ReadingSession _toSession(ReadingSessionRow r, String? liveTitle) =>
      ReadingSession(
        id: r.id,
        bookId: r.bookId,
        bookTitle: liveTitle ?? r.bookTitle,
        date: parseDayKey(r.date) ?? dateOnly(r.createdAt),
        startPage: r.startPage,
        endPage: r.endPage,
        durationMinutes: r.durationMinutes,
        notes: r.notes,
      );

  JoinedSelectStatement<HasResultSet, dynamic> _query() {
    return _db.select(_db.readingSessions).join([
      leftOuterJoin(
        _db.personalBooks,
        _db.personalBooks.id.equalsExp(_db.readingSessions.bookId),
      ),
    ]);
  }

  List<ReadingSession> _map(List<TypedResult> rows) => [
    for (final r in rows)
      _toSession(
        r.readTable(_db.readingSessions),
        r.readTableOrNull(_db.personalBooks)?.title,
      ),
  ];

  @override
  Stream<List<ReadingSession>> watchAll() {
    final q = _query()
      ..orderBy([
        OrderingTerm.desc(_db.readingSessions.date),
        OrderingTerm.desc(_db.readingSessions.id),
      ]);
    return q.watch().map(_map);
  }

  @override
  Stream<List<ReadingSession>> watchForBook(int bookId) {
    final q = _query()
      ..where(_db.readingSessions.bookId.equals(bookId))
      ..orderBy([
        OrderingTerm.desc(_db.readingSessions.date),
        OrderingTerm.desc(_db.readingSessions.id),
      ]);
    return q.watch().map(_map);
  }

  /// A session of the same book and day whose pages overlap, if any.
  Future<ReadingSession?> _conflict(
    int bookId,
    ReadingSessionDraft d, {
    int? excludeId,
  }) async {
    final q = _query()
      ..where(
        _db.readingSessions.bookId.equals(bookId) &
            _db.readingSessions.date.equals(dayKey(d.date)) &
            _db.readingSessions.startPage.isSmallerThanValue(d.endPage) &
            _db.readingSessions.endPage.isBiggerThanValue(d.startPage) &
            (excludeId == null
                ? const Constant(true)
                : _db.readingSessions.id.equals(excludeId).not()),
      )
      ..limit(1);
    final rows = await q.get();
    return rows.isEmpty ? null : _map(rows).first;
  }

  void _check(ReadingSessionDraft d) {
    if (d.startPage < 0 || d.endPage <= d.startPage) {
      throw ArgumentError('Invalid page range ${d.startPage}-${d.endPage}');
    }
  }

  @override
  Future<int> logSession(int bookId, ReadingSessionDraft draft) {
    _check(draft);
    return _db.transaction(() async {
      final row = await (_db.select(
        _db.personalBooks,
      )..where((b) => b.id.equals(bookId))).getSingleOrNull();
      if (row == null) throw const BookNotFound();
      final book = _toBook(row);
      if (book.hasTotalPages && draft.endPage > book.totalPages!) {
        throw ArgumentError('Session ends after the last page');
      }
      final clash = await _conflict(bookId, draft);
      if (clash != null) throw SessionConflict(clash);

      final id = await _db
          .into(_db.readingSessions)
          .insert(
            ReadingSessionsCompanion.insert(
              bookId: Value(bookId),
              bookTitle: book.title,
              date: dayKey(draft.date),
              startPage: draft.startPage,
              endPage: draft.endPage,
              durationMinutes: Value(draft.durationMinutes),
              notes: Value(_blankToNull(draft.notes)),
            ),
          );

      final u = BookProgressRules.afterSession(
        book,
        endPage: draft.endPage,
        day: draft.date,
      );
      await (_db.update(
        _db.personalBooks,
      )..where((b) => b.id.equals(bookId))).write(
        PersonalBooksCompanion(
          currentPage: Value(u.currentPage),
          status: Value(u.status.name),
          startDate: Value(u.startDate == null ? null : dayKey(u.startDate!)),
          completedDate: Value(
            u.completedDate == null ? null : dayKey(u.completedDate!),
          ),
          updatedAt: Value(DateTime.now()),
        ),
      );
      return id;
    });
  }

  @override
  Future<void> updateSession(int id, ReadingSessionDraft draft) {
    _check(draft);
    return _db.transaction(() async {
      final row = await (_db.select(
        _db.readingSessions,
      )..where((s) => s.id.equals(id))).getSingleOrNull();
      if (row == null) return;
      final bookId = row.bookId;
      if (bookId != null) {
        final clash = await _conflict(bookId, draft, excludeId: id);
        if (clash != null) throw SessionConflict(clash);
      }
      await (_db.update(
        _db.readingSessions,
      )..where((s) => s.id.equals(id))).write(
        ReadingSessionsCompanion(
          date: Value(dayKey(draft.date)),
          startPage: Value(draft.startPage),
          endPage: Value(draft.endPage),
          durationMinutes: Value(draft.durationMinutes),
          notes: Value(_blankToNull(draft.notes)),
        ),
      );
    });
  }

  @override
  Future<void> deleteSession(int id) async {
    await (_db.delete(_db.readingSessions)..where((s) => s.id.equals(id))).go();
  }
}

class DriftReadingGoalRepository implements ReadingGoalRepository {
  DriftReadingGoalRepository(this._db);
  final AppDatabase _db;

  @override
  Stream<ReadingGoals> watchGoals() {
    final q = _db.select(_db.readingGoalRecords)..limit(1);
    return q.watchSingleOrNull().map(
      (r) => r == null
          ? ReadingGoals.none
          : ReadingGoals(dailyPages: r.dailyPages, weeklyPages: r.weeklyPages),
    );
  }

  @override
  Future<void> saveGoals(ReadingGoals goals) {
    return _db.transaction(() async {
      final existing = await (_db.select(
        _db.readingGoalRecords,
      )..limit(1)).getSingleOrNull();
      final companion = ReadingGoalRecordsCompanion(
        dailyPages: Value(goals.dailyPages),
        weeklyPages: Value(goals.weeklyPages),
        updatedAt: Value(DateTime.now()),
      );
      if (existing == null) {
        await _db.into(_db.readingGoalRecords).insert(companion);
      } else {
        await (_db.update(
          _db.readingGoalRecords,
        )..where((g) => g.id.equals(existing.id))).write(companion);
      }
    });
  }
}
