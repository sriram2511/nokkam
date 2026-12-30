import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../data/providers.dart';
import '../../../domain/services/settings_validators.dart';
import '../../../core/utils/date_utils.dart';
import '../../health/sheets/height_sheet.dart';
import '../../health/providers/health_providers.dart';
import '../widgets/settings_widgets.dart';

/// Your name and height. Both stay on this device. Nothing here is sent
/// anywhere.
class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key});

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  bool _loaded = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    ref
        .read(settingsRepositoryProvider)
        .watchDisplayName()
        .first
        .then((name) {
          if (!mounted || _loaded) return;
          _name.text = name ?? '';
          _loaded = true;
        })
        .catchError((_) {});
  }

  @override
  void dispose() {
    _name.dispose();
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
          .read(settingsRepositoryProvider)
          .setDisplayName(SettingsValidators.normaliseName(_name.text));
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Profile saved.')));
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
    final height = ref.watch(heightCmProvider).value;

    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          const SettingsLabel('NAME'),
          Form(
            key: _formKey,
            child: TextFormField(
              controller: _name,
              maxLength: SettingsValidators.maxDisplayName,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Display name',
                hintText: 'Optional',
              ),
              validator: (v) => SettingsValidators.displayName(v ?? ''),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(
                _error!,
                style: text.bodySmall?.copyWith(color: p.danger),
              ),
            ),
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: _saving ? null : _save,
              child: const Text('Save name'),
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          const SettingsLabel('BODY'),
          SettingsGroup(
            children: [
              ListTile(
                title: const Text('Height'),
                subtitle: const Text('Used for BMI on the Health page'),
                trailing: Text(
                  height == null ? 'Not set' : '${trimDecimal(height)} cm',
                  style: text.bodyMedium?.copyWith(color: p.textSecondary),
                ),
                onTap: () => showHeightSheet(context, current: height),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
