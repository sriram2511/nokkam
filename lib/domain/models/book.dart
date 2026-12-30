import '../../core/utils/date_utils.dart';

enum BookStatus {
  notStarted('Not started'),
  reading('Reading'),
  completed('Completed'),
  paused('Paused');

  const BookStatus(this.label);
  final String label;

  static BookStatus fromName(String? name) => BookStatus.values.firstWhere(
    (s) => s.name == name,
    orElse: () => BookStatus.notStarted,
  );
}

/// A book in the personal library. Everything here belongs to the user. The
/// catalogue fields (publisher, description and so on) were copied when the
/// book was added and are never refreshed automatically.
class PersonalBook {
  const PersonalBook({
    required this.id,
    required this.title,
    this.author,
    this.totalPages,
    this.currentPage = 0,
    this.startDate,
    this.completedDate,
    this.status = BookStatus.notStarted,
    this.coverUrl,
    this.description,
    this.publisher,
    this.publishedDate,
    this.isbn10,
    this.isbn13,
    this.notes,
    this.rating,
    this.isFavourite = false,
    this.volumeId,
  });

  final int id;
  final String title;
  final String? author;

  /// Null when unknown.
  final int? totalPages;
  final int currentPage;

  /// Local calendar days, midnight.
  final DateTime? startDate;
  final DateTime? completedDate;
  final BookStatus status;
  final String? coverUrl;
  final String? description;
  final String? publisher;

  /// As given by the source, for example `2011` or `2011-05-03`.
  final String? publishedDate;
  final String? isbn10;
  final String? isbn13;
  final String? notes;

  /// 1 to 5, or null when not rated.
  final int? rating;
  final bool isFavourite;

  /// Google Books volume ID, when the book came from there.
  final String? volumeId;

  bool get hasTotalPages => totalPages != null && totalPages! > 0;

  /// Percent complete as 0..1. Null when the page count is unknown.
  double? get progressFraction => ReadingMath.fraction(currentPage, totalPages);

  /// Whole percent, 0..100. Null when the page count is unknown.
  int? get progressPercent => ReadingMath.percent(currentPage, totalPages);

  /// Pages left. Null when the page count is unknown.
  int? get remainingPages => ReadingMath.remaining(currentPage, totalPages);

  /// "2011" from `2011` or `2011-05-03`.
  String? get publishedYear => ReadingMath.yearOf(publishedDate);

  String get authorOrUnknown =>
      (author == null || author!.isEmpty) ? 'Unknown author' : author!;
}

/// Input for creating or replacing a personal book.
class BookDraft {
  const BookDraft({
    required this.title,
    this.author,
    this.totalPages,
    this.currentPage = 0,
    this.startDate,
    this.completedDate,
    this.status = BookStatus.notStarted,
    this.coverUrl,
    this.description,
    this.publisher,
    this.publishedDate,
    this.isbn10,
    this.isbn13,
    this.notes,
    this.rating,
    this.isFavourite = false,
    this.volumeId,
  });

  final String title;
  final String? author;
  final int? totalPages;
  final int currentPage;
  final DateTime? startDate;
  final DateTime? completedDate;
  final BookStatus status;
  final String? coverUrl;
  final String? description;
  final String? publisher;
  final String? publishedDate;
  final String? isbn10;
  final String? isbn13;
  final String? notes;
  final int? rating;
  final bool isFavourite;
  final String? volumeId;

  /// A new library entry from catalogue data. Reading progress, notes and
  /// rating start empty: the catalogue never supplies them.
  factory BookDraft.fromVolume(BookVolume v) => BookDraft(
    title: v.title,
    author: v.authorsText,
    totalPages: v.pageCount,
    coverUrl: v.coverUrl,
    description: v.description,
    publisher: v.publisher,
    publishedDate: v.publishedDate,
    isbn10: v.isbn10,
    isbn13: v.isbn13,
    volumeId: v.volumeId,
  );

  factory BookDraft.fromBook(PersonalBook b) => BookDraft(
    title: b.title,
    author: b.author,
    totalPages: b.totalPages,
    currentPage: b.currentPage,
    startDate: b.startDate,
    completedDate: b.completedDate,
    status: b.status,
    coverUrl: b.coverUrl,
    description: b.description,
    publisher: b.publisher,
    publishedDate: b.publishedDate,
    isbn10: b.isbn10,
    isbn13: b.isbn13,
    notes: b.notes,
    rating: b.rating,
    isFavourite: b.isFavourite,
    volumeId: b.volumeId,
  );
}

/// Outcome of adding a book: either it was added, or it already exists.
class AddBookResult {
  const AddBookResult.added(int this.id) : duplicateOf = null;
  const AddBookResult.duplicate(PersonalBook this.duplicateOf) : id = null;

  final int? id;
  final PersonalBook? duplicateOf;

  bool get wasAdded => id != null;
}

/// A book as described by the Google Books catalogue. Any field except the
/// ID and title can be missing.
class BookVolume {
  const BookVolume({
    required this.volumeId,
    required this.title,
    this.subtitle,
    this.authors = const [],
    this.description,
    this.publisher,
    this.publishedDate,
    this.pageCount,
    this.isbn10,
    this.isbn13,
    this.categories = const [],
    this.language,
    this.coverUrl,
    this.previewLink,
    this.infoLink,
  });

  final String volumeId;
  final String title;
  final String? subtitle;
  final List<String> authors;
  final String? description;
  final String? publisher;
  final String? publishedDate;
  final int? pageCount;
  final String? isbn10;
  final String? isbn13;
  final List<String> categories;
  final String? language;
  final String? coverUrl;
  final String? previewLink;
  final String? infoLink;

  String? get authorsText => authors.isEmpty ? null : authors.join(', ');

  String? get publishedYear => ReadingMath.yearOf(publishedDate);
}

/// One page of search results.
class BookSearchResult {
  const BookSearchResult({
    required this.query,
    required this.startIndex,
    required this.items,
    required this.totalItems,
    required this.fetchedAt,
    this.fromCache = false,
    this.offlineFallback,
  });

  final String query;
  final int startIndex;
  final List<BookVolume> items;

  /// The catalogue's estimate. Can change between requests.
  final int totalItems;
  final DateTime fetchedAt;

  /// True when this came from the local cache, not a new request.
  final bool fromCache;

  /// Set when a request failed and this saved copy is shown instead.
  final BookCatalogFailure? offlineFallback;

  int get nextIndex => startIndex + items.length;
}

enum BookCatalogFailureKind {
  /// No connection, timeout or DNS failure.
  offline,

  /// HTTP 429, or a quota error from the API.
  rateLimited,

  /// The API rejected the key.
  badKey,

  /// HTTP 5xx.
  server,

  /// The response could not be understood.
  unexpected,
}

class BookCatalogFailure implements Exception {
  const BookCatalogFailure(this.kind, [this.detail]);

  final BookCatalogFailureKind kind;
  final String? detail;

  @override
  String toString() =>
      'BookCatalogFailure($kind${detail == null ? '' : ': $detail'})';
}

/// One logged reading session.
class ReadingSession {
  const ReadingSession({
    required this.id,
    this.bookId,
    required this.bookTitle,
    required this.date,
    required this.startPage,
    required this.endPage,
    this.durationMinutes,
    this.notes,
  });

  final int id;

  /// Null once the book has been deleted. The history stays.
  final int? bookId;

  /// The title when the session was logged, or the book's current title.
  final String bookTitle;

  /// Local calendar day, midnight.
  final DateTime date;
  final int startPage;
  final int endPage;
  final int? durationMinutes;
  final String? notes;

  int get pagesRead => endPage - startPage;
}

class ReadingSessionDraft {
  const ReadingSessionDraft({
    required this.date,
    required this.startPage,
    required this.endPage,
    this.durationMinutes,
    this.notes,
  });

  final DateTime date;
  final int startPage;
  final int endPage;
  final int? durationMinutes;
  final String? notes;
}

/// Thrown when a session overlaps one already logged for the same book and
/// day, which would count the same pages twice.
class SessionConflict implements Exception {
  const SessionConflict(this.existing);
  final ReadingSession existing;
}

/// Thrown when the book does not exist (for example, it was deleted).
class BookNotFound implements Exception {
  const BookNotFound();
}

/// Reading goals. A null value means no goal. No defaults are assumed.
class ReadingGoals {
  const ReadingGoals({this.dailyPages, this.weeklyPages});

  static const none = ReadingGoals();

  final int? dailyPages;
  final int? weeklyPages;

  bool get hasAny => dailyPages != null || weeklyPages != null;

  @override
  bool operator ==(Object other) =>
      other is ReadingGoals &&
      other.dailyPages == dailyPages &&
      other.weeklyPages == weeklyPages;

  @override
  int get hashCode => Object.hash(dailyPages, weeklyPages);
}

/// Pure arithmetic on pages and progress.
abstract final class ReadingMath {
  /// 0..1, or null when [total] is unknown or not positive.
  static double? fraction(int current, int? total) {
    if (total == null || total <= 0) return null;
    return (current / total).clamp(0.0, 1.0);
  }

  /// Whole percent, 0..100, rounded down so 99.6% never shows as complete.
  static int? percent(int current, int? total) {
    final f = fraction(current, total);
    return f == null ? null : (f * 100).floor();
  }

  /// Pages left, never negative. Null when [total] is unknown.
  static int? remaining(int current, int? total) {
    if (total == null || total <= 0) return null;
    return (total - current).clamp(0, total);
  }

  /// "2011" from `2011`, `2011-05` or `2011-05-03`. Null if there is none.
  static String? yearOf(String? published) {
    if (published == null) return null;
    final m = RegExp(r'^\s*(\d{4})').firstMatch(published);
    return m?.group(1);
  }

  /// First day (Monday) of the week containing [day].
  static DateTime weekStart(DateTime day) {
    final d = dateOnly(day);
    return DateTime(d.year, d.month, d.day - (d.weekday - DateTime.monday));
  }
}
