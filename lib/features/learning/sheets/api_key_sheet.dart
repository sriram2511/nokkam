import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../data/providers.dart';
import '../../shared/sheet_utils.dart';
import '../providers/learning_providers.dart';

Future<void> showApiKeySheet(BuildContext context) {
  return showFormSheet<void>(context, builder: (_) => const ApiKeySheet());
}

/// Stores the user's own Google Books API key on this device. The key is
/// never part of the app's source.
class ApiKeySheet extends ConsumerStatefulWidget {
  const ApiKeySheet({super.key});

  @override
  ConsumerState<ApiKeySheet> createState() => _ApiKeySheetState();
}

class _ApiKeySheetState extends ConsumerState<ApiKeySheet> {
  final _key = TextEditingController();
  bool _hidden = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    ref
        .read(settingsRepositoryProvider)
        .watchBooksApiKey()
        .first
        .then((k) {
          if (mounted && _key.text.isEmpty && k != null) _key.text = k;
        })
        .catchError((_) {});
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _save(String? value) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final v = value?.trim();
      await ref
          .read(settingsRepositoryProvider)
          .setBooksApiKey(v == null || v.isEmpty ? null : v);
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
    final hasSaved = ref.watch(booksApiKeyProvider).value != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Google Books API key', style: text.titleMedium),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Searching for new books needs your own free Google API key. '
          'In the Google Cloud console, create a project, enable the '
          '"Books API" and create an API key. Paste it here. It stays on '
          'this device. Your library, progress and history never need it.',
          style: text.bodySmall,
        ),
        const SizedBox(height: AppSpacing.lg),
        TextField(
          controller: _key,
          obscureText: _hidden,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: 'API key',
            suffixIcon: IconButton(
              tooltip: _hidden ? 'Show key' : 'Hide key',
              icon: Icon(
                _hidden
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              onPressed: () => setState(() => _hidden = !_hidden),
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(_error!, style: text.bodySmall?.copyWith(color: p.danger)),
        ],
        const SizedBox(height: AppSpacing.lg),
        FilledButton(
          onPressed: _saving ? null : () => _save(_key.text),
          child: const Text('Save key'),
        ),
        if (hasSaved)
          TextButton(
            onPressed: _saving ? null : () => _save(null),
            style: TextButton.styleFrom(foregroundColor: p.danger),
            child: const Text('Remove saved key'),
          ),
      ],
    );
  }
}
