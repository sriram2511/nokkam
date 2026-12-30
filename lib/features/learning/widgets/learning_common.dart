import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../domain/models/book.dart';
import '../../dashboard/widgets/dashboard_primitives.dart';

/// Book cover from a URL. Shows a plain placeholder when there is no cover,
/// or when it cannot be loaded (for example offline). Covers are not stored
/// on the device.
class BookCover extends StatelessWidget {
  const BookCover({super.key, this.url, this.width = 48});

  final String? url;
  final double width;

  /// Covers are roughly 2:3.
  double get height => width * 1.5;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final placeholder = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: p.muted,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: p.border),
      ),
      child: Icon(
        Icons.menu_book_outlined,
        size: width * 0.42,
        color: p.textSecondary,
      ),
    );
    final u = url;
    if (u == null || u.isEmpty) return placeholder;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Image.network(
        u,
        width: width,
        height: height,
        fit: BoxFit.cover,
        // Decode near display size to keep memory low.
        cacheWidth: (width * 3).round(),
        errorBuilder: (_, _, _) => placeholder,
        loadingBuilder: (_, child, progress) =>
            progress == null ? child : placeholder,
      ),
    );
  }
}

/// Small label for a reading status.
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.status});

  final BookStatus status;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final active = status == BookStatus.reading;
    final done = status == BookStatus.completed;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: active || done ? p.primary.withValues(alpha: 0.14) : p.muted,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        status.label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          fontSize: 11,
          color: active || done ? p.primary : p.textSecondary,
        ),
      ),
    );
  }
}

/// "120 of 300 pages" or "120 pages read" when the total is unknown.
String progressText(PersonalBook b) => b.hasTotalPages
    ? '${b.currentPage} of ${b.totalPages} pages'
    : '${b.currentPage} pages read';

/// A library row: cover, title, author, status and progress.
class BookCard extends StatelessWidget {
  const BookCard({super.key, required this.book, required this.onTap});

  final PersonalBook book;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final fraction = book.progressFraction;
    return DashboardCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BookCover(url: book.coverUrl, width: 44),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        book.title,
                        style: text.titleMedium?.copyWith(fontSize: 15),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (book.isFavourite)
                      Padding(
                        padding: const EdgeInsets.only(left: AppSpacing.xs),
                        child: Icon(Icons.star, size: 16, color: p.primary),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  book.authorOrUnknown,
                  style: text.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: AppSpacing.sm),
                StatusChip(status: book.status),
                if (fraction != null &&
                    book.status != BookStatus.notStarted) ...[
                  const SizedBox(height: AppSpacing.sm),
                  ThinProgressBar(value: fraction),
                ],
                if (book.status != BookStatus.notStarted) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    book.progressPercent == null
                        ? progressText(book)
                        : '${progressText(book)} · ${book.progressPercent}%',
                    style: text.labelMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One to five stars. Tapping the current rating clears it.
class RatingStars extends StatelessWidget {
  const RatingStars({super.key, required this.rating, this.onChanged});

  final int? rating;
  final ValueChanged<int?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          IconButton(
            tooltip: '$i ${i == 1 ? 'star' : 'stars'}',
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            padding: EdgeInsets.zero,
            onPressed: onChanged == null
                ? null
                : () => onChanged!(rating == i ? null : i),
            icon: Icon(
              (rating ?? 0) >= i ? Icons.star : Icons.star_border,
              size: 24,
              color: (rating ?? 0) >= i ? p.primary : p.textSecondary,
            ),
          ),
      ],
    );
  }
}

/// Copies [b] into a draft with some fields replaced. Pass a closure to set
/// a nullable field, which lets a field be cleared.
BookDraft redraft(
  PersonalBook b, {
  String? Function()? notes,
  int? Function()? rating,
}) => BookDraft(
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
  notes: notes != null ? notes() : b.notes,
  rating: rating != null ? rating() : b.rating,
  isFavourite: b.isFavourite,
  volumeId: b.volumeId,
);

/// A label and value row for details lists.
class DetailRow extends StatelessWidget {
  const DetailRow(this.label, this.value, {super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 110, child: Text(label, style: text.bodySmall)),
          Expanded(child: Text(value, style: text.bodyMedium)),
        ],
      ),
    );
  }
}

/// Plain scroll body with the same padding as the other modules.
class LearningScroll extends StatelessWidget {
  const LearningScroll({super.key, required this.children, this.bottom = 88});

  final List<Widget> children;

  /// Extra space so a floating button never covers the last item.
  final double bottom;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        bottom,
      ),
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.md),
          children[i],
        ],
      ],
    );
  }
}
