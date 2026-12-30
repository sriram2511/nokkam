import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/providers.dart';
import '../../../domain/models/book.dart';
import '../../../domain/services/reading_rules.dart';
import '../../shared/sheet_utils.dart';
import '../providers/learning_providers.dart';
import 'book_form_sheet.dart';

/// Logs a reading session for [bookId], or lets the user pick a book.
Future<void> showLogReadingSheet(BuildContext context, {int? bookId}) {
  return showFormSheet<void>(
    context,
    builder: (_) => LogReadingSheet(bookId: bookId),
  );
}

/// Edits a logged session. The book cannot be changed.
Future<void> showEditSessionSheet(
  BuildContext context,
  ReadingSession session,
) {
  return showFormSheet<void>(
    context,
    builder: (_) => LogReadingSheet(session: session),
  );
}

class LogReadingSheet extends ConsumerStatefulWidget {
  const LogReadingSheet({super.key, this.bookId, this.session});

  final int? bookId;
  final ReadingSession? session;

  @override
  ConsumerState<LogReadingSheet> createState() => _LogReadingSheetState();
}

class _LogReadingSheetState extends ConsumerState<LogReadingSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _start;
  late final TextEditingController _end;
  late final TextEditingController _minutes;
  late final TextEditingController _notes;
  late DateTime _date;
  int? _bookId;
  bool _startTouched = false;
  bool _saving = false;
  String? _error;

  bool get _editing => widget.session != null;

  @override
  void initState() {
    super.initState();
    final s = widget.session;
    _date = dateOnly(s?.date ?? ref.read(clockProvider)());
    _bookId = s?.bookId ?? widget.bookId;
    _start = TextEditingController(text: s?.startPage.toString());
    _end = TextEditingController(text: s?.endPage.toString());
    _minutes = TextEditingController(text: s?.durationMinutes?.toString());
    _notes = TextEditingController(text: s?.notes);
    final id = _bookId;
    if (!_editing && id != null) {
      // Start where the book is, unless the user has typed something.
      ref
          .read(bookRepositoryProvider)
          .getBook(id)
          .then((b) {
            if (!mounted || b == null || _startTouched) return;
            if (_start.text.isEmpty) _start.text = b.currentPage.toString();
          })
          .catchError((_) {});
    }
  }

  @override
  void dispose() {
    _start.dispose();
    _end.dispose();
    _minutes.dispose();
    _notes.dispose();
    super.dispose();
  }

  PersonalBook? _book(List<PersonalBook> books) {
    for (final b in books) {
      if (b.id == _bookId) return b;
    }
    return null;
  }

  void _pick(PersonalBook b) {
    setState(() {
      _bookId = b.id;
      _error = null;
      // Start where the book is, unless the user already typed a start.
      if (!_startTouched) _start.text = b.currentPage.toString();
    });
  }

  Future<void> _pickDate() async {
    final today = dateOnly(ref.read(clockProvider)());
    final picked = await showDatePicker(
      context: context,
      initialDate: _date.isAfter(today) ? today : _date,
      firstDate: DateTime(2000),
      lastDate: today,
    );
    if (picked != null) setState(() => _date = dateOnly(picked));
  }

  Future<void> _save(PersonalBook? book) async {
    if (!_formKey.currentState!.validate()) return;
    final start = ReadingValidators.parseWhole(_start.text)!;
    final end = ReadingValidators.parseWhole(_end.text)!;
    final draft = ReadingSessionDraft(
      date: _date,
      startPage: start,
      endPage: end,
      durationMinutes: ReadingValidators.parseWhole(_minutes.text),
      notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
    );
    setState(() {
      _saving = true;
      _error = null;
    });
    final repo = ref.read(readingSessionRepositoryProvider);
    try {
      if (_editing) {
        await repo.updateSession(widget.session!.id, draft);
      } else {
        await repo.logSession(book!.id, draft);
      }
      if (mounted) Navigator.of(context).pop();
    } on SessionConflict catch (c) {
      _fail(
        'Pages ${c.existing.startPage} to ${c.existing.endPage} are already '
        'logged for this book on this day. Edit that session instead.',
      );
    } on BookNotFound {
      _fail('This book is no longer in your library.');
    } catch (_) {
      _fail('Could not save. Please try again.');
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final booksAsync = ref.watch(booksProvider);
    final books = booksAsync.value ?? const <PersonalBook>[];
    final book = _book(books);
    final today = dateOnly(ref.read(clockProvider)());

    // Sessions of a deleted book can still be edited, but with no page limit.
    final total = book?.totalPages;

    if (!_editing && booksAsync.hasValue && books.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Log reading', style: text.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Add a book to your library first, then log your reading.',
            style: text.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.lg),
          FilledButton(
            onPressed: () async {
              final nav = Navigator.of(context);
              final id = await showBookFormSheet(context);
              if (id != null && mounted) nav.pop();
            },
            child: const Text('Add a book'),
          ),
        ],
      );
    }

    final selectable = [
      for (final b in books)
        if (b.status != BookStatus.completed || b.id == _bookId) b,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _editing ? 'Edit reading session' : 'Log reading',
          style: text.titleMedium,
        ),
        const SizedBox(height: AppSpacing.lg),
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_editing)
                Text(widget.session!.bookTitle, style: text.bodyLarge)
              else
                DropdownButtonFormField<int>(
                  initialValue: _bookId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Book'),
                  items: [
                    for (final b in selectable)
                      DropdownMenuItem(
                        value: b.id,
                        child: Text(
                          b.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (id) {
                    final b = books.firstWhere((b) => b.id == id);
                    _pick(b);
                  },
                  validator: (v) => v == null ? 'Choose a book' : null,
                ),
              const SizedBox(height: AppSpacing.md),
              InkWell(
                onTap: _pickDate,
                borderRadius: BorderRadius.circular(AppRadius.sm),
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Date',
                    suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
                  ),
                  child: Text(relativeDayLabel(_date, today)),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _start,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => _startTouched = true,
                      decoration: const InputDecoration(labelText: 'From page'),
                      validator: (v) => ReadingValidators.page(
                        v ?? '',
                        empty: 'Enter a page',
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: TextFormField(
                      controller: _end,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'To page'),
                      validator: (v) {
                        final base = ReadingValidators.page(
                          v ?? '',
                          total: total,
                        );
                        if (base != null) return base;
                        final s = ReadingValidators.parseWhole(_start.text);
                        final e = ReadingValidators.parseWhole(v ?? '')!;
                        return s == null
                            ? null
                            : ReadingValidators.sessionRange(
                                s,
                                e,
                                total: total,
                              );
                      },
                    ),
                  ),
                ],
              ),
              if (book != null && total != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  '${book.title} has $total pages.',
                  style: text.labelMedium,
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _minutes,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Minutes (optional)',
                ),
                validator: (v) => ReadingValidators.duration(v ?? ''),
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _notes,
                maxLines: 2,
                maxLength: ReadingValidators.maxSessionNotes,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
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
          onPressed: _saving ? null : () => _save(book),
          child: Text(_editing ? 'Save session' : 'Log reading'),
        ),
      ],
    );
  }
}
