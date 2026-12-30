import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../shared/sheet_utils.dart';

/// Asks for one line of text, for example a routine step or a milestone.
/// [onSave] receives the trimmed text. A thrown error shows a message and
/// keeps the sheet open.
Future<void> showTextEntrySheet(
  BuildContext context, {
  required String title,
  required String label,
  required String saveLabel,
  required Future<void> Function(String text) onSave,
  String? initial,
  int maxLength = 80,
}) {
  return showFormSheet<void>(
    context,
    builder: (_) => _TextEntrySheet(
      title: title,
      label: label,
      saveLabel: saveLabel,
      initial: initial,
      maxLength: maxLength,
      onSave: onSave,
    ),
  );
}

class _TextEntrySheet extends StatefulWidget {
  const _TextEntrySheet({
    required this.title,
    required this.label,
    required this.saveLabel,
    required this.onSave,
    required this.maxLength,
    this.initial,
  });

  final String title;
  final String label;
  final String saveLabel;
  final String? initial;
  final int maxLength;
  final Future<void> Function(String text) onSave;

  @override
  State<_TextEntrySheet> createState() => _TextEntrySheetState();
}

class _TextEntrySheetState extends State<_TextEntrySheet> {
  final _formKey = GlobalKey<FormState>();
  late final _controller = TextEditingController(text: widget.initial);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(_controller.text.trim());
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
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(widget.title, style: text.titleMedium),
          const SizedBox(height: AppSpacing.lg),
          TextFormField(
            controller: _controller,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            maxLength: widget.maxLength,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _saving ? null : _save(),
            decoration: InputDecoration(labelText: widget.label),
            validator: (v) => (v == null || v.trim().isEmpty)
                ? 'Enter a ${widget.label.toLowerCase()}'
                : null,
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              _error!,
              style: text.bodySmall?.copyWith(color: context.palette.danger),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(widget.saveLabel),
          ),
        ],
      ),
    );
  }
}
