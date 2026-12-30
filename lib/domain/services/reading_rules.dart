import 'dart:math' as math;

import '../../core/utils/date_utils.dart';
import '../models/book.dart';

/// What changes on a book after a progress or status update.
class BookProgressUpdate {
  const BookProgressUpdate({
    required this.currentPage,
    required this.status,
    this.startDate,
    this.completedDate,
  });

  final int currentPage;
  final BookStatus status;
  final DateTime? startDate;
  final DateTime? completedDate;
}

/// Rules for how reading activity moves a book between statuses. Pure, so it
/// is easy to test. None of these touch reading sessions.
abstract final class BookProgressRules {
  /// After a session ending on [endPage], on [day].
  ///
  /// The current page never goes backwards (a session logged for an earlier
  /// day does not undo later progress). A book that was not started or paused
  /// becomes Reading. Reaching the last page completes it.
  static BookProgressUpdate afterSession(
    PersonalBook b, {
    required int endPage,
    required DateTime day,
  }) {
    final d = dateOnly(day);
    final page = math.max(b.currentPage, endPage);
    var status = b.status;
    var completed = b.completedDate;
    var start = b.startDate;

    if (status == BookStatus.notStarted || status == BookStatus.paused) {
      status = BookStatus.reading;
    }
    if (start == null || d.isBefore(start)) start = d;
    if (b.hasTotalPages && page >= b.totalPages!) {
      status = BookStatus.completed;
      completed ??= d;
    }
    return BookProgressUpdate(
      currentPage: page,
      status: status,
      startDate: start,
      completedDate: status == BookStatus.completed ? completed : null,
    );
  }

  /// After the user sets the current page by hand (a correction). History is
  /// not involved. Paused books stay paused.
  static BookProgressUpdate withPage(PersonalBook b, int page, DateTime today) {
    final d = dateOnly(today);
    var status = b.status;
    var start = b.startDate;
    var completed = b.completedDate;

    if (page > 0 && status == BookStatus.notStarted) {
      status = BookStatus.reading;
      start ??= d;
    }
    if (b.hasTotalPages) {
      if (page >= b.totalPages!) {
        status = BookStatus.completed;
        start ??= d;
        completed ??= d;
      } else if (status == BookStatus.completed) {
        status = BookStatus.reading;
        completed = null;
      }
    }
    return BookProgressUpdate(
      currentPage: page,
      status: status,
      startDate: start,
      completedDate: status == BookStatus.completed ? completed : null,
    );
  }

  /// After the user picks a status. Never erases progress or dates, except
  /// that a book leaving Completed loses its completion date and a completed
  /// book with a known page count moves to its last page.
  static BookProgressUpdate withStatus(
    PersonalBook b,
    BookStatus status,
    DateTime today,
  ) {
    final d = dateOnly(today);
    var page = b.currentPage;
    var start = b.startDate;
    var completed = b.completedDate;

    switch (status) {
      case BookStatus.notStarted:
      case BookStatus.paused:
        completed = null;
      case BookStatus.reading:
        completed = null;
        start ??= d;
      case BookStatus.completed:
        start ??= d;
        completed ??= d;
        if (b.hasTotalPages) page = b.totalPages!;
    }
    return BookProgressUpdate(
      currentPage: page,
      status: status,
      startDate: start,
      completedDate: completed,
    );
  }
}

/// Input checks for Learning forms. Each returns an error message, or null.
abstract final class ReadingValidators {
  static const maxTitle = 200;
  static const maxAuthor = 200;
  static const maxNotes = 2000;
  static const maxSessionNotes = 500;
  static const maxPages = 20000;

  /// Digits only: "1,000" must not silently become 1.
  static int? parseWhole(String raw) {
    final t = raw.trim();
    return RegExp(r'^\d+$').hasMatch(t) ? int.tryParse(t) : null;
  }

  static String? title(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return 'Enter a title';
    if (t.length > maxTitle) return 'Use $maxTitle characters or fewer';
    return null;
  }

  static String? author(String raw) => raw.trim().length > maxAuthor
      ? 'Use $maxAuthor characters or fewer'
      : null;

  /// Optional. Blank means unknown.
  static String? totalPages(String raw) {
    if (raw.trim().isEmpty) return null;
    final v = parseWhole(raw);
    if (v == null) return 'Use digits only';
    if (v < 1 || v > maxPages) return 'Enter 1 to $maxPages pages';
    return null;
  }

  /// A page number, checked against [total] when the page count is known.
  static String? page(String raw, {int? total, String empty = 'Enter a page'}) {
    if (raw.trim().isEmpty) return empty;
    final v = parseWhole(raw);
    if (v == null) return 'Use digits only';
    if (v > maxPages) return 'Enter a page up to $maxPages';
    if (total != null && v > total) return 'This book has $total pages';
    return null;
  }

  static String? rating(int? v) =>
      v != null && (v < 1 || v > 5) ? 'Rating is 1 to 5' : null;

  /// Optional minutes.
  static String? duration(String raw) {
    if (raw.trim().isEmpty) return null;
    final v = parseWhole(raw);
    if (v == null) return 'Use digits only';
    if (v < 1 || v > 1440) return 'Enter 1 to 1,440 minutes';
    return null;
  }

  /// Optional goal in pages. Blank clears it.
  static String? goal(String raw) {
    if (raw.trim().isEmpty) return null;
    final v = parseWhole(raw);
    if (v == null) return 'Use digits only';
    if (v < 1 || v > 5000) return 'Enter 1 to 5,000 pages';
    return null;
  }

  /// A session's page range. Returns an error message or null.
  static String? sessionRange(int start, int end, {int? total}) {
    if (start < 0 || end < 0) return 'Pages cannot be negative';
    if (end <= start) return 'The end page must be after the start page';
    if (total != null && end > total) return 'This book has $total pages';
    return null;
  }

  static String? notDateInFuture(DateTime day, DateTime now) =>
      dateOnly(day).isAfter(dateOnly(now))
      ? 'Choose today or an earlier day'
      : null;
}
