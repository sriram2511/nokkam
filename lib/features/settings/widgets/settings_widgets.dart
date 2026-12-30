import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../domain/models/personal_data.dart';
import '../../../data/providers.dart';
import '../providers/settings_providers.dart';

/// Small caps label above a group, as on the other pages.
class SettingsLabel extends StatelessWidget {
  const SettingsLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.md),
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelSmall
          ?.copyWith(color: context.palette.textSecondary),
    ),
  );
}

/// A label on the left and a value on the right, for read-only facts.
class SettingsFactRow extends StatelessWidget {
  const SettingsFactRow({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: text.bodyMedium)),
          const SizedBox(width: AppSpacing.md),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: text.bodyMedium?.copyWith(
                color: context.palette.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A divider-separated list of tappable settings rows.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: p.border),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, color: p.border),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// `512 B`, `12.4 KB`, `3.1 MB`.
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// Shows what [scope] will delete, with row counts, and asks for
/// confirmation. Returns true only when the user confirms and the delete has
/// finished. "Everything" also needs the word DELETE typed.
Future<bool> confirmClearScope(BuildContext context, DataScope scope) async {
  final done = await showDialog<bool>(
    context: context,
    builder: (_) => _ClearDialog(scope: scope),
  );
  return done == true;
}

class _ClearDialog extends ConsumerStatefulWidget {
  const _ClearDialog({required this.scope});
  final DataScope scope;

  @override
  ConsumerState<_ClearDialog> createState() => _ClearDialogState();
}

class _ClearDialogState extends ConsumerState<_ClearDialog> {
  final _typed = TextEditingController();
  bool _busy = false;
  String? _error;

  static const _phrase = 'DELETE';

  @override
  void initState() {
    super.initState();
    _typed.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  bool get _needsPhrase => widget.scope == DataScope.everything;

  bool get _canDelete => !_busy && (!_needsPhrase || _typed.text == _phrase);

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(personalDataRepositoryProvider).clear(widget.scope);
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Nothing was deleted. Please try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope;
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final counts = ref.watch(clearCountsProvider(scope));

    return AlertDialog(
      title: Text('Clear ${scope.label.toLowerCase()}?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(scope.description, style: text.bodyMedium),
            const SizedBox(height: AppSpacing.md),
            Text(
              'Will be deleted',
              style: text.labelSmall?.copyWith(color: p.textSecondary),
            ),
            const SizedBox(height: AppSpacing.xs),
            counts.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(AppSpacing.sm),
                child: LinearProgressIndicator(),
              ),
              error: (_, _) => Text(
                "Couldn't count the rows. Nothing has been deleted.",
                style: text.bodyMedium?.copyWith(color: p.danger),
              ),
              data: (list) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final c in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                      child: Text(
                        '${c.label}: ${c.count}',
                        style: text.bodyMedium,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              scope == DataScope.everything
                  ? 'Settings will be reset. This cannot be undone.'
                  : 'Other modules are kept. This cannot be undone.',
              style: text.bodySmall?.copyWith(color: p.textSecondary),
            ),
            if (_needsPhrase) ...[
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _typed,
                enabled: !_busy,
                decoration: const InputDecoration(
                  labelText: 'Type DELETE to confirm',
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(_error!, style: text.bodySmall?.copyWith(color: p.danger)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: p.danger,
            foregroundColor: p.background,
          ),
          onPressed: _canDelete && counts.hasValue ? _delete : null,
          child: Text(_busy ? 'Deleting...' : 'Delete'),
        ),
      ],
    );
  }
}
