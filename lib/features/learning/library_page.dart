import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import '../../domain/models/book.dart';
import '../dashboard/widgets/dashboard_primitives.dart';
import 'book_details_page.dart';
import 'discover_page.dart';
import 'providers/learning_providers.dart';
import 'sheets/book_form_sheet.dart';
import 'widgets/learning_common.dart';

/// Which books the library list shows.
enum LibraryFilter {
  all('All'),
  reading('Reading'),
  notStarted('Not started'),
  paused('Paused'),
  completed('Completed'),
  favourites('Favourites');

  const LibraryFilter(this.label);
  final String label;

  bool matches(PersonalBook b) => switch (this) {
    all => true,
    reading => b.status == BookStatus.reading,
    notStarted => b.status == BookStatus.notStarted,
    paused => b.status == BookStatus.paused,
    completed => b.status == BookStatus.completed,
    favourites => b.isFavourite,
  };
}

/// Books that match [filter] and [query] (title or author), in title order.
List<PersonalBook> filterBooks(
  List<PersonalBook> books,
  LibraryFilter filter,
  String query,
) {
  final q = query.trim().toLowerCase();
  final out = [
    for (final b in books)
      if (filter.matches(b) &&
          (q.isEmpty ||
              b.title.toLowerCase().contains(q) ||
              (b.author ?? '').toLowerCase().contains(q)))
        b,
  ];
  out.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  return out;
}

class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  LibraryFilter _filter = LibraryFilter.all;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final books = ref.watch(booksProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('My library'),
        shape: Border(bottom: BorderSide(color: p.border)),
        actions: [
          IconButton(
            tooltip: 'Discover books',
            icon: const Icon(Icons.travel_explore_outlined),
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const DiscoverPage()),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add a book',
        onPressed: () => showBookFormSheet(context),
        child: const Icon(Icons.add),
      ),
      body: books.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: InlineError(
            message: "Couldn't load your library.",
            onRetry: () => ref.invalidate(booksProvider),
          ),
        ),
        data: (all) {
          if (all.isEmpty) return const _EmptyLibrary();
          final shown = filterBooks(all, _filter, _query);
          return ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              88,
            ),
            children: [
              TextField(
                onChanged: (v) => setState(() => _query = v),
                decoration: const InputDecoration(
                  hintText: 'Search your library',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final f in LibraryFilter.values)
                      Padding(
                        padding: const EdgeInsets.only(right: AppSpacing.sm),
                        child: ChoiceChip(
                          label: Text(f.label),
                          selected: f == _filter,
                          onSelected: (_) => setState(() => _filter = f),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
                  child: Center(
                    child: Text(
                      'No books match.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                )
              else
                for (final b in shown)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.md),
                    child: BookCard(
                      book: b,
                      onTap: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => BookDetailsPage(bookId: b.id),
                        ),
                      ),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.menu_book_outlined, size: 36, color: p.textSecondary),
            const SizedBox(height: AppSpacing.md),
            Text('Your library is empty', style: text.titleMedium),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Add a book by hand, or find one on Google Books.',
              style: text.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.lg),
            Wrap(
              spacing: AppSpacing.sm,
              alignment: WrapAlignment.center,
              children: [
                FilledButton(
                  onPressed: () => showBookFormSheet(context),
                  child: const Text('Add a book'),
                ),
                OutlinedButton(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(builder: (_) => const DiscoverPage()),
                  ),
                  child: const Text('Discover books'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
