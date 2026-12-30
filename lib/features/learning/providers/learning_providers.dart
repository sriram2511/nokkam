import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart';
import '../../../domain/models/book.dart';
import '../../../domain/services/google_books_parser.dart';
import '../../../domain/services/reading_stats.dart';

final booksProvider = StreamProvider.autoDispose<List<PersonalBook>>(
  (ref) => ref.watch(bookRepositoryProvider).watchBooks(),
);

final bookProvider = StreamProvider.autoDispose.family<PersonalBook?, int>(
  (ref, id) => ref.watch(bookRepositoryProvider).watchBook(id),
);

final allSessionsProvider = StreamProvider.autoDispose<List<ReadingSession>>(
  (ref) => ref.watch(readingSessionRepositoryProvider).watchAll(),
);

final bookSessionsProvider = StreamProvider.autoDispose
    .family<List<ReadingSession>, int>(
      (ref, bookId) =>
          ref.watch(readingSessionRepositoryProvider).watchForBook(bookId),
    );

final readingGoalsProvider = StreamProvider.autoDispose<ReadingGoals>(
  (ref) => ref.watch(readingGoalRepositoryProvider).watchGoals(),
);

final booksApiKeyProvider = StreamProvider.autoDispose<String?>(
  (ref) => ref.watch(settingsRepositoryProvider).watchBooksApiKey(),
);

/// Totals, goals and streaks, all derived from the sessions.
final readingStatsProvider = Provider.autoDispose<AsyncValue<ReadingStats>>((
  ref,
) {
  final today = ref.watch(clockProvider)();
  final goals = ref.watch(readingGoalsProvider).value ?? ReadingGoals.none;
  return ref
      .watch(allSessionsProvider)
      .whenData(
        (sessions) =>
            ReadingStats.compute(sessions, today: today, goals: goals),
      );
});

/// IDs and ISBNs of books already in the library, for the "In library" state.
class LibraryKeys {
  const LibraryKeys(this.volumeIds, this.isbns);
  final Set<String> volumeIds;
  final Set<String> isbns;

  bool contains(BookVolume v) =>
      volumeIds.contains(v.volumeId) ||
      (v.isbn13 != null && isbns.contains(v.isbn13)) ||
      (v.isbn10 != null && isbns.contains(v.isbn10));
}

final libraryKeysProvider = Provider.autoDispose<LibraryKeys>((ref) {
  final books = ref.watch(booksProvider).value ?? const [];
  return LibraryKeys(
    {
      for (final b in books)
        if (b.volumeId != null) b.volumeId!,
    },
    {
      for (final b in books) ...[
        if (b.isbn13 != null) b.isbn13!,
        if (b.isbn10 != null) b.isbn10!,
      ],
    },
  );
});

enum DiscoverPhase { idle, loading, loaded, failed }

/// What the Discover page shows. Results from several pages are appended.
class DiscoverState {
  const DiscoverState({
    this.phase = DiscoverPhase.idle,
    this.query = '',
    this.items = const [],
    this.totalItems = 0,
    this.nextIndex = 0,
    this.loadingMore = false,
    this.failure,
    this.moreFailure,
    this.fromCache = false,
    this.offlineFallback,
  });

  final DiscoverPhase phase;

  /// The `q` value that was searched.
  final String query;
  final List<BookVolume> items;
  final int totalItems;
  final int nextIndex;
  final bool loadingMore;

  /// Set when [phase] is failed.
  final BookCatalogFailure? failure;

  /// Set when loading another page failed. The earlier results stay.
  final BookCatalogFailure? moreFailure;

  /// True when the first page came from the local cache.
  final bool fromCache;
  final BookCatalogFailure? offlineFallback;

  bool get hasMore => nextIndex < totalItems && items.isNotEmpty;
}

class DiscoverController extends Notifier<DiscoverState> {
  int _generation = 0;

  @override
  DiscoverState build() {
    // A reply that arrives after the page closes is dropped.
    ref.onDispose(() => _generation++);
    return const DiscoverState();
  }

  /// Starts a new search. A blank search resets the page.
  Future<void> search(String text, SearchField field) async {
    final q = BookQueryBuilder.build(text, field);
    final generation = ++_generation;
    if (q == null) {
      state = const DiscoverState();
      return;
    }
    state = DiscoverState(phase: DiscoverPhase.loading, query: q);
    try {
      final r = await ref.read(bookCatalogRepositoryProvider).search(q);
      if (generation != _generation) return;
      state = DiscoverState(
        phase: DiscoverPhase.loaded,
        query: q,
        items: r.items,
        totalItems: r.totalItems,
        nextIndex: r.nextIndex,
        fromCache: r.fromCache,
        offlineFallback: r.offlineFallback,
      );
    } on BookCatalogFailure catch (f) {
      if (generation != _generation) return;
      state = DiscoverState(phase: DiscoverPhase.failed, query: q, failure: f);
    } catch (_) {
      if (generation != _generation) return;
      state = DiscoverState(
        phase: DiscoverPhase.failed,
        query: q,
        failure: const BookCatalogFailure(BookCatalogFailureKind.unexpected),
      );
    }
  }

  /// Repeats the last search, ignoring the saved copy.
  Future<void> refresh() async {
    final q = state.query;
    if (q.isEmpty) return;
    final generation = ++_generation;
    state = DiscoverState(phase: DiscoverPhase.loading, query: q);
    try {
      final r = await ref
          .read(bookCatalogRepositoryProvider)
          .search(q, forceRefresh: true);
      if (generation != _generation) return;
      state = DiscoverState(
        phase: DiscoverPhase.loaded,
        query: q,
        items: r.items,
        totalItems: r.totalItems,
        nextIndex: r.nextIndex,
        fromCache: r.fromCache,
        offlineFallback: r.offlineFallback,
      );
    } on BookCatalogFailure catch (f) {
      if (generation != _generation) return;
      state = DiscoverState(phase: DiscoverPhase.failed, query: q, failure: f);
    }
  }

  Future<void> loadMore() async {
    final s = state;
    if (s.phase != DiscoverPhase.loaded || s.loadingMore || !s.hasMore) return;
    final generation = _generation;
    state = DiscoverState(
      phase: s.phase,
      query: s.query,
      items: s.items,
      totalItems: s.totalItems,
      nextIndex: s.nextIndex,
      loadingMore: true,
      fromCache: s.fromCache,
      offlineFallback: s.offlineFallback,
    );
    try {
      final r = await ref
          .read(bookCatalogRepositoryProvider)
          .search(s.query, startIndex: s.nextIndex);
      if (generation != _generation) return;
      final seen = {for (final v in s.items) v.volumeId};
      state = DiscoverState(
        phase: DiscoverPhase.loaded,
        query: s.query,
        items: [
          ...s.items,
          for (final v in r.items)
            if (!seen.contains(v.volumeId)) v,
        ],
        totalItems: r.totalItems,
        // An empty page ends the list, even if totalItems says otherwise.
        nextIndex: r.items.isEmpty ? r.totalItems : r.nextIndex,
        fromCache: s.fromCache,
        offlineFallback: s.offlineFallback ?? r.offlineFallback,
      );
    } on BookCatalogFailure catch (f) {
      if (generation != _generation) return;
      state = DiscoverState(
        phase: s.phase,
        query: s.query,
        items: s.items,
        totalItems: s.totalItems,
        nextIndex: s.nextIndex,
        moreFailure: f,
        fromCache: s.fromCache,
        offlineFallback: s.offlineFallback,
      );
    }
  }
}

final discoverProvider =
    NotifierProvider.autoDispose<DiscoverController, DiscoverState>(
      DiscoverController.new,
    );
