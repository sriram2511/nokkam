import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/date_utils.dart';
import '../../data/providers.dart';
import '../../domain/models/health_metric.dart';
import '../../domain/services/weight_validator.dart';
import '../dashboard/providers/dashboard_providers.dart';
import '../settings/providers/settings_providers.dart';
import '../shared/sheet_utils.dart';

/// Pass [initial] to open the sheet already editing that (manual) record.
Future<void> showWeightSheet(BuildContext context, {HealthMetric? initial}) {
  return showFormSheet<void>(
    context,
    builder: (_) => WeightSheet(initial: initial),
  );
}

/// Log a weight, and correct or delete recent entries.
class WeightSheet extends ConsumerStatefulWidget {
  const WeightSheet({super.key, this.initial});

  final HealthMetric? initial;

  @override
  ConsumerState<WeightSheet> createState() => _WeightSheetState();
}

class _WeightSheetState extends ConsumerState<WeightSheet> {
  final _formKey = GlobalKey<FormState>();
  final _value = TextEditingController();

  /// Null until the user picks one. A new entry then uses the unit chosen in
  /// Settings. An edited entry keeps its own unit.
  WeightUnit? _unit;
  DateTime? _date;
  HealthMetric? _editing;
  bool _saving = false;
  String? _error;

  DateTime get _now => ref.read(clockProvider)();

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial != null) {
      _editing = initial;
      _unit = WeightUnit.fromLabel(initial.unit);
      _date = dateOnly(initial.measuredAt);
      _value.text = trimDecimal(initial.value);
    }
  }

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  void _startEditing(HealthMetric m) {
    setState(() {
      _editing = m;
      _unit = WeightUnit.fromLabel(m.unit);
      _date = dateOnly(m.measuredAt);
      _value.text = trimDecimal(m.value);
      _error = null;
    });
  }

  void _cancelEditing() {
    setState(() {
      _editing = null;
      _date = null;
      _value.clear();
      _error = null;
    });
  }

  Future<void> _pickDate(DateTime current) async {
    final now = _now;
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(now.year - 5),
      lastDate: dateOnly(now),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  /// Keeps the original time when the day is unchanged, uses the current time
  /// for today, and noon for any other day.
  DateTime _measuredAt(DateTime day) {
    final now = _now;
    final editing = _editing;
    if (editing != null && dateOnly(editing.measuredAt) == day) {
      return editing.measuredAt;
    }
    if (day == dateOnly(now)) return now;
    return DateTime(day.year, day.month, day.day, 12);
  }

  Future<void> _save(WeightUnit unit, DateTime day) async {
    if (!_formKey.currentState!.validate()) return;
    final dateError = WeightValidator.validateDate(day, _now);
    if (dateError != null) {
      setState(() => _error = dateError);
      return;
    }
    final value = WeightValidator.parse(_value.text)!;
    final repo = ref.read(healthRepositoryProvider);
    final editing = _editing;

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (editing == null) {
        await repo.addMetric(
          type: HealthMetricType.weight,
          value: value,
          unit: unit.label,
          measuredAt: _measuredAt(day),
        );
        if (mounted) Navigator.of(context).pop();
      } else {
        await repo.updateMetric(
          editing.id,
          value: value,
          unit: unit.label,
          measuredAt: _measuredAt(day),
        );
        if (mounted && widget.initial != null) {
          // Opened to edit one record: close once it is saved.
          Navigator.of(context).pop();
        } else if (mounted) {
          setState(() => _saving = false);
          _cancelEditing();
        }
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

  Future<void> _delete(HealthMetric m) async {
    final ok = await confirmDestructive(
      context,
      title: 'Delete entry?',
      message:
          '${trimDecimal(m.value)} ${m.unit} on '
          '${formatShortDate(m.measuredAt, today: _now)} will be removed.',
      confirmLabel: 'Delete',
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(healthRepositoryProvider).deleteMetric(m.id);
      if (_editing?.id == m.id && mounted) {
        widget.initial != null ? Navigator.of(context).pop() : _cancelEditing();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not delete. Please try again.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final recents = ref.watch(recentWeightsProvider);
    // Imported records are read-only, so only manual ones can be edited here.
    final editable = recents.value?.where((m) => m.isManual).toList() ?? [];

    // A new entry starts in the unit chosen in Settings. Editing keeps the
    // unit the record was saved with.
    final unit =
        _unit ??
        WeightUnit.fromLabel(
          ref.watch(unitSystemProvider).value?.weightUnitLabel ?? 'kg',
        );
    final day = _date ?? dateOnly(_now);
    final isEditing = _editing != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(isEditing ? 'Edit weight' : 'Log weight', style: text.titleMedium),
        const SizedBox(height: AppSpacing.lg),
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _value,
                      autofocus: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Weight (${unit.label})',
                      ),
                      validator: (v) =>
                          WeightValidator.validateValue(v ?? '', unit),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  SegmentedButton<WeightUnit>(
                    showSelectedIcon: false,
                    segments: [
                      for (final u in WeightUnit.values)
                        ButtonSegment(value: u, label: Text(u.label)),
                    ],
                    selected: {unit},
                    onSelectionChanged: (s) => setState(() => _unit = s.first),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              OutlinedButton.icon(
                onPressed: () => _pickDate(day),
                icon: const Icon(Icons.calendar_today_outlined, size: 18),
                label: Text('Measured ${relativeDayLabel(day, _now)}'),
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
          onPressed: _saving ? null : () => _save(unit, day),
          child: Text(isEditing ? 'Save changes' : 'Save weight'),
        ),
        if (isEditing)
          TextButton(
            onPressed: _cancelEditing,
            child: const Text('Cancel edit'),
          ),
        if (editable.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          Text('RECENT ENTRIES', style: text.labelSmall),
          const SizedBox(height: AppSpacing.xs),
          for (final m in editable)
            _RecentRow(
              metric: m,
              now: _now,
              selected: _editing?.id == m.id,
              onEdit: () => _startEditing(m),
              onDelete: () => _delete(m),
            ),
        ],
      ],
    );
  }
}

class _RecentRow extends StatelessWidget {
  const _RecentRow({
    required this.metric,
    required this.now,
    required this.selected,
    required this.onEdit,
    required this.onDelete,
  });

  final HealthMetric metric;
  final DateTime now;
  final bool selected;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    return Container(
      decoration: BoxDecoration(
        color: selected ? p.muted : null,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: onEdit,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.md,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${trimDecimal(metric.value)} ${metric.unit}',
                        style: text.bodyLarge,
                      ),
                    ),
                    Text(
                      relativeDayLabel(metric.measuredAt, now),
                      style: text.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Delete entry',
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline, size: 20),
          ),
        ],
      ),
    );
  }
}
