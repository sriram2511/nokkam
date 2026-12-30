import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/date_utils.dart';
import '../../data/providers.dart';
import '../../domain/models/book.dart';
import '../dashboard/widgets/dashboard_primitives.dart';
import '../health/widgets/health_common.dart';
import '../shared/sheet_utils.dart';
import 'providers/learning_providers.dart';
import 'sheets/book_edit_sheets.dart';
import 'sheets/book_form_sheet.dart';
import 'sheets/log_reading_sheet.dart';
import 'widgets/learning_common.dart';

enum _Menu { edit, delete }

class BookDetailsPage extends ConsumerWidget {
  const BookDetailsPage({super.key, required this.bookId});

  final int bookId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final book = ref.watch(bookProvider(bookId));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Book'),
        shape: Border(bottom: BorderSide(color: p.border)),
        actions: [
          if (book.value != null) ..._actions(context, ref, book.value!),
        ],
      ),
      body: book.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: InlineError(
            message: "Couldn't load this book.",
            onRetry: () => ref.invalidate(bookProvider(bookId)),
          ),
        ),
        data: (b) => b == null
            ? const Center(
                child: Text('This book is no longer in your library.'),
              )
            : _Body(book: b),
      ),
    );
  }

  List<Widget> _actions(BuildContext context, WidgetRef ref, PersonalBook b) {
    return [
      IconButton(
        tooltip: b.isFavourite ? 'Remove from favourites' : 'Add to favourites',
        icon: Icon(b.isFavourite ? Icons.star : Icons.star_border),
        onPressed: () => runGuarded(
          context,
          () => ref
              .read(bookRepositoryProvider)
              .setFavourite(b.id, !b.isFavourite),
        ),
      ),
      PopupMenuButton<_Menu>(
        tooltip: 'More',
        onSelected: (m) async {
          switch (m) {
            case _Menu.edit:
              await showBookFormSheet(context, book: b);
            case _Menu.delete:
              final ok = await confirmDestructive(
                context,
                title: 'Delete this book?',
                message:
                    '"${b.title}" and your notes and rating for it will be '
                    'removed. Your reading history stays, so your totals and '
                    'streaks do not change.',
                confirmLabel: 'Delete',
              );
              if (!ok || !context.mounted) return;
              final nav = Navigator.of(context);
              await runGuarded(
                context,
                () => ref.read(bookRepositoryProvider).deleteBook(b.id),
              );
              nav.pop();
          }
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: _Menu.edit, child: Text('Edit')),
          PopupMenuItem(value: _Menu.delete, child: Text('Delete')),
        ],
      ),
    ];
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.book});

  final PersonalBook book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final b = book;
    final today = ref.watch(clockProvider)();
    final meta = [
      if (b.publisher != null) b.publisher!,
      if (b.publishedYear != null) b.publishedYear!,
    ].join(' · ');

    return LearningScroll(
      bottom: AppSpacing.xxl,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            BookCover(url: b.coverUrl, width: 84),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(b.title, style: text.titleLarge),
                  const SizedBox(height: AppSpacing.xs),
                  Text(b.authorOrUnknown, style: text.bodyMedium),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(meta, style: text.bodySmall),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  RatingStars(
                    rating: b.rating,
                    onChanged: (r) => runGuarded(
                      context,
                      () => ref
                          .read(bookRepositoryProvider)
                          .updateBook(b.id, redraft(b, rating: () => r)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        HealthCard(
          title: 'Status',
          child: ChoiceRow<BookStatus>(
            options: BookStatus.values,
            selected: b.status,
            labelOf: (s) => s.label,
            onSelected: (s) => runGuarded(
              context,
              () => ref
                  .read(bookRepositoryProvider)
                  .setStatus(b.id, s, today: today),
            ),
          ),
        ),
        _ProgressCard(book: b),
        DashboardCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DetailRow(
                'Started',
                b.startDate == null
                    ? 'Not yet'
                    : formatShortDate(b.startDate!, today: today),
              ),
              DetailRow(
                'Finished',
                b.completedDate == null
                    ? '--'
                    : formatShortDate(b.completedDate!, today: today),
              ),
              if (b.isbn13 != null) DetailRow('ISBN-13', b.isbn13!),
              if (b.isbn10 != null) DetailRow('ISBN-10', b.isbn10!),
            ],
          ),
        ),
        HealthCard(
          title: 'Your notes',
          actionLabel: b.notes == null ? 'Add' : 'Edit',
          onAction: () => showNotesSheet(context, b),
          child: Text(
            b.notes ?? 'No notes yet.',
            style: b.notes == null
                ? text.bodyMedium?.copyWith(
                    color: context.palette.textSecondary,
                  )
                : text.bodyMedium,
          ),
        ),
        if (b.description != null)
          HealthCard(
            title: 'About this book',
            child: _Description(b.description!),
          ),
        _SessionsCard(book: b),
      ],
    );
  }
}

class _ProgressCard extends ConsumerWidget {
  const _ProgressCard({required this.book});

  final PersonalBook book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final b = book;
    final fraction = b.progressFraction;
    final remaining = b.remainingPages;
    return HealthCard(
      title: 'Progress',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (fraction != null) ...[
            ThinProgressBar(value: fraction),
            const SizedBox(height: AppSpacing.sm),
          ],
          Text(
            b.progressPercent == null
                ? progressText(b)
                : '${progressText(b)} · ${b.progressPercent}%',
            style: text.bodyLarge,
          ),
          const SizedBox(height: 2),
          Text(
            b.status == BookStatus.completed
                ? 'Finished'
                : remaining == null
                ? 'Total pages not set. Edit the book to add it.'
                : '$remaining pages left',
            style: text.bodySmall,
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              FilledButton(
                onPressed: () => showLogReadingSheet(context, bookId: b.id),
                child: const Text('Log reading'),
              ),
              OutlinedButton(
                onPressed: () => showSetPageSheet(context, b),
                child: const Text('Set page'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Description extends StatefulWidget {
  const _Description(this.text);

  final String text;

  @override
  State<_Description> createState() => _DescriptionState();
}

class _DescriptionState extends State<_Description> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    final long = widget.text.length > 240;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.text,
          style: style,
          maxLines: _open || !long ? null : 5,
          overflow: _open || !long ? null : TextOverflow.ellipsis,
        ),
        if (long)
          TextButton(
            onPressed: () => setState(() => _open = !_open),
            child: Text(_open ? 'Show less' : 'Show more'),
          ),
      ],
    );
  }
}

class _SessionsCard extends ConsumerWidget {
  const _SessionsCard({required this.book});

  final PersonalBook book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessions = ref.watch(bookSessionsProvider(book.id));
    final today = ref.watch(clockProvider)();
    return HealthCard(
      title: 'Reading sessions',
      child: AsyncSection<List<ReadingSession>>(
        value: sessions,
        onRetry: () => ref.invalidate(bookSessionsProvider(book.id)),
        builder: (list) {
          if (list.isEmpty) {
            return const EmptyHint(
              message: 'No sessions yet. Log reading to start a history.',
            );
          }
          return Column(
            children: [
              for (final s in list)
                SessionTile(session: s, today: today, showBook: false),
            ],
          );
        },
      ),
    );
  }
}

/// One logged session, with edit and delete.
class SessionTile extends ConsumerWidget {
  const SessionTile({
    super.key,
    required this.session,
    required this.today,
    this.showBook = true,
  });

  final ReadingSession session;
  final DateTime today;
  final bool showBook;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final s = session;
    final detail = [
      'pages ${s.startPage} to ${s.endPage}',
      if (s.durationMinutes != null) '${s.durationMinutes} min',
    ].join(' · ');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(
        showBook
            ? '${s.pagesRead} pages · ${s.bookTitle}'
            : '${s.pagesRead} pages',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '${relativeDayLabel(s.date, today)} · $detail'
        '${s.notes == null ? '' : '\n${s.notes}'}',
        style: text.bodySmall,
      ),
      isThreeLine: s.notes != null,
      trailing: PopupMenuButton<String>(
        tooltip: 'Session options',
        onSelected: (v) async {
          if (v == 'edit') {
            await showEditSessionSheet(context, s);
          } else {
            final ok = await confirmDestructive(
              context,
              title: 'Delete this session?',
              message:
                  'It will no longer count towards your totals and streaks. '
                  'Your current page stays as it is.',
              confirmLabel: 'Delete',
            );
            if (ok && context.mounted) {
              await runGuarded(
                context,
                () => ref
                    .read(readingSessionRepositoryProvider)
                    .deleteSession(s.id),
              );
            }
          }
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'edit', child: Text('Edit')),
          PopupMenuItem(value: 'delete', child: Text('Delete')),
        ],
      ),
    );
  }
}
