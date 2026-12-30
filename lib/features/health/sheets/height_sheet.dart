import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/providers.dart';
import '../../../domain/services/health_validators.dart';
import '../../shared/sheet_utils.dart';

Future<void> showHeightSheet(BuildContext context, {double? current}) {
  return showFormSheet<void>(
    context,
    builder: (_) => HeightSheet(current: current),
  );
}

/// Sets the height used for BMI. Stored in centimetres.
class HeightSheet extends ConsumerStatefulWidget {
  const HeightSheet({super.key, this.current});

  final double? current;

  @override
  ConsumerState<HeightSheet> createState() => _HeightSheetState();
}

class _HeightSheetState extends ConsumerState<HeightSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _height = TextEditingController(
    text: widget.current == null ? '' : trimDecimal(widget.current!),
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _height.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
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
    final repo = ref.read(settingsRepositoryProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Your height', style: text.titleMedium),
        const SizedBox(height: AppSpacing.lg),
        Form(
          key: _formKey,
          child: TextFormField(
            controller: _height,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Height (cm)'),
            validator: (v) => HealthValidators.heightCm(v ?? ''),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Used only to calculate BMI. Stored on this device.',
          style: text.bodySmall,
        ),
        if (_error != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(_error!, style: text.bodySmall?.copyWith(color: p.danger)),
        ],
        const SizedBox(height: AppSpacing.lg),
        FilledButton(
          onPressed: _saving
              ? null
              : () {
                  if (!_formKey.currentState!.validate()) return;
                  final cm = HealthValidators.parse(_height.text)!;
                  _run(() => repo.setHeightCm(cm));
                },
          child: const Text('Save height'),
        ),
        if (widget.current != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: p.danger),
            onPressed: _saving
                ? null
                : () => _run(() => repo.setHeightCm(null)),
            child: const Text('Remove height'),
          ),
      ],
    );
  }
}
