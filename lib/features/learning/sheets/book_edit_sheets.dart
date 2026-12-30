import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../data/providers.dart';
import '../../../domain/models/book.dart';
import '../../../domain/services/reading_rules.dart';
import '../../shared/sheet_utils.dart';
import '../widgets/learning_common.dart';

Future<void> showSetPageSheet(BuildContext context, PersonalBook book) {
  return showFormSheet<void>(context, builder: (_) => SetPageSheet(book: book));
}

Future<void> showNotesSheet(BuildContext context, PersonalBook book) {
  return showFormSheet<void>(context, builder: (_) => NotesSheet(book: book));
}

/// Sets the current page directly. This is a correction: it does not add or
/// remove any reading session.
class SetPageSheet extends ConsumerStatefulWidget {
  const SetPageSheet({super.key, required this.book});

  final PersonalBook book;

  @override
  ConsumerState<SetPageSheet> createState() => _SetPageSheetState();
}

class _SetPageSheetState extends ConsumerState<SetPageSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _page = TextEditingController(
    text: widget.book.currentPage.toString(),
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(bookRepositoryProvider)
          .setCurrentPage(
            widget.book.id,
            ReadingValidators.parseWhole(_page.text)!,
            today: ref.read(clockProvider)(),
          );
      if (mounted) Navigator.of(context).pop();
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
    final total = widget.book.totalPages;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Set current page', style: text.titleMedium),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Use this to correct your place. It does not add a reading '
          'session. To record pages you read, use Log reading.',
          style: text.bodySmall,
        ),
        const SizedBox(height: AppSpacing.lg),
        Form(
          key: _formKey,
          child: TextFormField(
            controller: _page,
            keyboardType: TextInputType.number,
            autofocus: true,
            decoration: InputDecoration(
              labelText: total == null
                  ? 'Current page'
                  : 'Current page (of $total)',
            ),
            validator: (v) => ReadingValidators.page(v ?? '', total: total),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(_error!, style: text.bodySmall?.copyWith(color: p.danger)),
        ],
        const SizedBox(height: AppSpacing.lg),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('Save page'),
        ),
      ],
    );
  }
}

class NotesSheet extends ConsumerStatefulWidget {
  const NotesSheet({super.key, required this.book});

  final PersonalBook book;

  @override
  ConsumerState<NotesSheet> createState() => _NotesSheetState();
}

class _NotesSheetState extends ConsumerState<NotesSheet> {
  late final _notes = TextEditingController(text: widget.book.notes);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final value = _notes.text.trim();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(bookRepositoryProvider)
          .updateBook(
            widget.book.id,
            redraft(widget.book, notes: () => value.isEmpty ? null : value),
          );
      if (mounted) Navigator.of(context).pop();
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Your notes', style: text.titleMedium),
        const SizedBox(height: AppSpacing.lg),
        TextField(
          controller: _notes,
          minLines: 4,
          maxLines: 10,
          maxLength: ReadingValidators.maxNotes,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Thoughts, quotes, takeaways',
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(_error!, style: text.bodySmall?.copyWith(color: p.danger)),
        ],
        const SizedBox(height: AppSpacing.lg),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('Save notes'),
        ),
      ],
    );
  }
}
