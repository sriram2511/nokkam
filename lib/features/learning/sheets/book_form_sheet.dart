import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../data/providers.dart';
import '../../../domain/models/book.dart';
import '../../../domain/services/reading_rules.dart';
import '../../shared/sheet_utils.dart';

/// Add a book by hand, or edit one. Returns the new book's ID when adding.
/// Editing changes only what is shown here. Progress, status, rating, notes,
/// dates and history are kept.
Future<int?> showBookFormSheet(BuildContext context, {PersonalBook? book}) {
  return showFormSheet<int>(context, builder: (_) => BookFormSheet(book: book));
}

class BookFormSheet extends ConsumerStatefulWidget {
  const BookFormSheet({super.key, this.book});

  final PersonalBook? book;

  @override
  ConsumerState<BookFormSheet> createState() => _BookFormSheetState();
}

class _BookFormSheetState extends ConsumerState<BookFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.book?.title);
  late final _author = TextEditingController(text: widget.book?.author);
  late final _pages = TextEditingController(
    text: widget.book?.totalPages?.toString(),
  );
  late final _cover = TextEditingController(text: widget.book?.coverUrl);
  late final _description = TextEditingController(
    text: widget.book?.description,
  );
  bool _saving = false;
  String? _error;

  bool get _editing => widget.book != null;

  @override
  void dispose() {
    _title.dispose();
    _author.dispose();
    _pages.dispose();
    _cover.dispose();
    _description.dispose();
    super.dispose();
  }

  String? _blank(String s) => s.trim().isEmpty ? null : s.trim();

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final repo = ref.read(bookRepositoryProvider);
    final old = widget.book;
    final total = ReadingValidators.parseWhole(_pages.text);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (old == null) {
        final result = await repo.addBook(
          BookDraft(
            title: _title.text.trim(),
            author: _blank(_author.text),
            totalPages: total,
            coverUrl: _blank(_cover.text),
            description: _blank(_description.text),
          ),
        );
        if (!result.wasAdded) {
          // Manual books have no IDs, so this only happens by a rare clash.
          throw StateError('duplicate');
        }
        if (mounted) Navigator.of(context).pop(result.id);
      } else {
        await repo.updateBook(
          old.id,
          BookDraft(
            title: _title.text.trim(),
            author: _blank(_author.text),
            totalPages: total,
            currentPage: old.currentPage,
            startDate: old.startDate,
            completedDate: old.completedDate,
            status: old.status,
            coverUrl: _blank(_cover.text),
            description: _blank(_description.text),
            publisher: old.publisher,
            publishedDate: old.publishedDate,
            isbn10: old.isbn10,
            isbn13: old.isbn13,
            notes: old.notes,
            rating: old.rating,
            isFavourite: old.isFavourite,
            volumeId: old.volumeId,
          ),
        );
        if (mounted) Navigator.of(context).pop(old.id);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save. Please try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final current = widget.book?.currentPage ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(_editing ? 'Edit book' : 'Add a book', style: text.titleMedium),
        if (_editing && widget.book!.volumeId != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Your progress, notes and history are not changed by editing.',
            style: text.bodySmall,
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _title,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Title'),
                validator: (v) => ReadingValidators.title(v ?? ''),
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _author,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Author'),
                validator: (v) => ReadingValidators.author(v ?? ''),
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _pages,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Total pages',
                  hintText: 'Leave empty if unknown',
                ),
                validator: (v) {
                  final base = ReadingValidators.totalPages(v ?? '');
                  if (base != null) return base;
                  final n = ReadingValidators.parseWhole(v ?? '');
                  if (n != null && n < current) {
                    return 'You are on page $current. Use $current or more.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _cover,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Cover image link (optional)',
                ),
                validator: (v) {
                  final t = (v ?? '').trim();
                  if (t.isEmpty) return null;
                  final u = Uri.tryParse(t);
                  return u != null &&
                          (u.scheme == 'https' || u.scheme == 'http')
                      ? null
                      : 'Use a link starting with https://';
                },
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _description,
                minLines: 2,
                maxLines: 5,
                maxLength: 4000,
                decoration: const InputDecoration(
                  labelText: 'Description (optional)',
                ),
              ),
            ],
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(_error!, style: text.bodySmall?.copyWith(color: p.danger)),
        ],
        const SizedBox(height: AppSpacing.lg),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_editing ? 'Save changes' : 'Add book'),
        ),
      ],
    );
  }
}
