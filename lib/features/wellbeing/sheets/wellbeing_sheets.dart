import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../domain/models/screen_time.dart';
import '../../../domain/models/usage_history.dart';
import '../../dashboard/providers/dashboard_providers.dart';
import '../../shared/sheet_utils.dart';
import '../providers/wellbeing_providers.dart';

/// Apps NOKKAM has seen: stored history plus today's usage, sorted by name.
List<KnownUsageApp> _candidateApps(WidgetRef ref) {
  final byPackage = <String, String>{};
  for (final a in ref.watch(knownUsageAppsProvider).value ?? const []) {
    byPackage[a.packageName] = a.label;
  }
  final today = ref.watch(screenTimeProvider).value;
  if (today is ScreenTimeAvailable) {
    for (final a in today.summary.apps) {
      byPackage[a.packageName] = a.label;
    }
  }
  return [
    for (final e in byPackage.entries)
      KnownUsageApp(packageName: e.key, label: e.value),
  ]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
}

/// Adds or edits a screen-time target. With [total] it sets the daily total.
Future<void> showUsageTargetSheet(
  BuildContext context, {
  UsageGoal? existing,
  bool total = false,
}) {
  return showFormSheet<void>(
    context,
    builder: (_) => _TargetSheet(existing: existing, total: total),
  );
}

class _TargetSheet extends ConsumerStatefulWidget {
  const _TargetSheet({required this.existing, required this.total});

  final UsageGoal? existing;
  final bool total;

  @override
  ConsumerState<_TargetSheet> createState() => _TargetSheetState();
}

class _TargetSheetState extends ConsumerState<_TargetSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _minutes = TextEditingController(
    text: widget.existing == null ? '' : '${widget.existing!.target.inMinutes}',
  );
  String? _package;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _package = widget.existing?.packageName;
  }

  @override
  void dispose() {
    _minutes.dispose();
    super.dispose();
  }

  Future<void> _save(List<KnownUsageApp> apps) async {
    if (!_formKey.currentState!.validate()) return;
    final minutes = int.parse(_minutes.text.trim());
    String? label;
    if (!widget.total) {
      label = apps
          .where((a) => a.packageName == _package)
          .map((a) => a.label)
          .firstOrNull;
      label ??= widget.existing?.appLabel ?? _package;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(wellbeingActionsProvider)
          .saveGoal(
            UsageGoal(
              packageName: widget.total ? null : _package,
              appLabel: label,
              target: Duration(minutes: minutes),
            ),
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
    final goals = ref.watch(usageGoalsProvider).value ?? const [];
    final taken = {
      for (final g in goals)
        if (!g.isTotal) g.packageName!,
    }..remove(widget.existing?.packageName);
    final apps = _candidateApps(ref);
    // Keep the current pick listed even after its target is saved.
    final choices = apps
        .where(
          (a) => !taken.contains(a.packageName) || a.packageName == _package,
        )
        .toList();
    final editing = widget.existing != null;
    final title = widget.total
        ? 'Daily screen-time target'
        : (editing ? 'Edit app target' : 'Add app target');

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, style: text.titleMedium),
          const SizedBox(height: AppSpacing.lg),
          if (!widget.total) ...[
            if (editing)
              InputDecorator(
                decoration: const InputDecoration(labelText: 'App'),
                child: Text(widget.existing!.appLabel ?? _package ?? ''),
              )
            else if (choices.isEmpty)
              Text(
                'No apps to choose from yet. Open the Today tab so NOKKAM can '
                'see which apps you use, then come back.',
                style: text.bodySmall,
              )
            else
              DropdownButtonFormField<String>(
                initialValue: _package,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'App'),
                items: [
                  for (final a in choices)
                    DropdownMenuItem(
                      value: a.packageName,
                      child: Text(a.label, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setState(() => _package = v),
                validator: (v) => v == null ? 'Choose an app' : null,
              ),
            const SizedBox(height: AppSpacing.md),
          ],
          TextFormField(
            controller: _minutes,
            autofocus: widget.total,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Minutes per day',
              helperText: 'From 1 to 1440 (24 hours).',
            ),
            onChanged: (_) => setState(() {}),
            validator: (v) {
              final n = int.tryParse((v ?? '').trim());
              if (n == null) return 'Enter a whole number of minutes';
              if (n < 1 || n > 1440) return 'Choose from 1 to 1440 minutes';
              return null;
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              for (final m in const [30, 60, 120, 180, 240])
                ActionChip(
                  label: Text(formatDuration(Duration(minutes: m))),
                  onPressed: () => setState(() => _minutes.text = '$m'),
                ),
            ],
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
            onPressed: _saving || (!widget.total && !editing && choices.isEmpty)
                ? null
                : () => _save(apps),
            child: const Text('Save target'),
          ),
        ],
      ),
    );
  }
}

/// Lets the user pick an app, for example to ignore in break alerts.
Future<KnownUsageApp?> showAppPickerSheet(
  BuildContext context, {
  required String title,
  required List<KnownUsageApp> apps,
}) {
  return showModalBottomSheet<KnownUsageApp>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.9,
      builder: (context, controller) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl,
              AppSpacing.xs,
              AppSpacing.xl,
              AppSpacing.sm,
            ),
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          Expanded(
            child: apps.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(AppSpacing.xl),
                    child: Text(
                      'No apps yet. Open the Today tab so NOKKAM can see which '
                      'apps you use.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  )
                : ListView.builder(
                    controller: controller,
                    itemCount: apps.length,
                    itemBuilder: (context, i) => ListTile(
                      title: Text(apps[i].label),
                      onTap: () => Navigator.of(context).pop(apps[i]),
                    ),
                  ),
          ),
        ],
      ),
    ),
  );
}

/// Apps NOKKAM knows about, for pickers.
List<KnownUsageApp> candidateUsageApps(WidgetRef ref) => _candidateApps(ref);
