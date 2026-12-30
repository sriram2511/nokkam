import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/providers.dart';
import '../../../domain/models/health_metric.dart';
import '../../../domain/services/health_validators.dart';
import '../../../domain/services/weight_validator.dart';
import '../../shared/sheet_utils.dart';
import '../health_metric_spec.dart';
import '../providers/health_providers.dart';
import '../weight_sheet.dart';

/// Opens the right entry sheet for [type]. Pass [initial] to edit a record.
/// Imported records are read-only and must not be passed here.
Future<void> showMetricEntrySheet(
  BuildContext context,
  HealthMetricType type, {
  HealthMetric? initial,
}) {
  if (type == HealthMetricType.weight) {
    return showWeightSheet(context, initial: initial);
  }
  return showFormSheet<void>(
    context,
    builder: (_) => MetricEntrySheet(type: type, initial: initial),
  );
}

/// Entry form for steps, distance, active minutes, calories, sleep and body
/// fat.
///
/// Daily-total types hold one manual entry per day, so choosing a day that
/// already has one loads it, and saving edits it. Body fat can have several
/// entries per day.
class MetricEntrySheet extends ConsumerStatefulWidget {
  const MetricEntrySheet({super.key, required this.type, this.initial});

  final HealthMetricType type;
  final HealthMetric? initial;

  @override
  ConsumerState<MetricEntrySheet> createState() => _MetricEntrySheetState();
}

class _MetricEntrySheetState extends ConsumerState<MetricEntrySheet> {
  final _formKey = GlobalKey<FormState>();
  final _value = TextEditingController();
  final _hours = TextEditingController();
  final _minutes = TextEditingController();

  DateTime? _date;
  DateTime? _prefilledDay;
  bool _saving = false;
  String? _error;

  HealthMetricType get _type => widget.type;
  MetricSpec get _spec => MetricSpec.of(_type);
  bool get _isSleep => _type == HealthMetricType.sleepMinutes;
  DateTime get _now => ref.read(clockProvider)();

  DateTime get _day {
    final initial = widget.initial;
    return _date ??
        (initial != null ? dateOnly(initial.measuredAt) : dateOnly(_now));
  }

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial != null && !_type.isDailyTotal) _fill(initial.value);
  }

  @override
  void dispose() {
    _value.dispose();
    _hours.dispose();
    _minutes.dispose();
    super.dispose();
  }

  void _fill(double? value) {
    if (_isSleep) {
      _hours.text = value == null ? '' : '${value ~/ 60}';
      _minutes.text = value == null ? '' : '${(value % 60).round()}';
    } else {
      _value.text = value == null
          ? ''
          : (_spec.allowDecimal
                ? trimDecimal(value)
                : value.round().toString());
    }
  }

  /// The manual record that saving would edit, or null if it would add one.
  HealthMetric? _existing(List<HealthMetric> records) {
    if (_type.isDailyTotal) {
      return records
          .where((m) => m.isManual && dateOnly(m.measuredAt) == _day)
          .lastOrNull;
    }
    return widget.initial;
  }

  /// Loads the chosen day's entry once per day, so saving again edits it.
  void _maybePrefill(List<HealthMetric> records) {
    if (!_type.isDailyTotal || _prefilledDay == _day) return;
    _prefilledDay = _day;
    setState(() => _fill(_existing(records)?.value));
  }

  Future<void> _pickDate() async {
    final now = _now;
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(now.year - 5),
      lastDate: dateOnly(now),
    );
    if (picked == null || !mounted) return;
    setState(() => _date = picked);
    final records = ref.read(healthMetricsProvider(_type)).value;
    if (records != null) _maybePrefill(records);
  }

  /// Keeps the original time when the day is unchanged, uses the current time
  /// for today, and noon for any other day.
  DateTime _measuredAt(DateTime day) {
    final now = _now;
    final initial = widget.initial;
    if (initial != null && dateOnly(initial.measuredAt) == day) {
      return initial.measuredAt;
    }
    if (day == dateOnly(now)) return now;
    return DateTime(day.year, day.month, day.day, 12);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final day = _day;
    final dateError = WeightValidator.validateDate(day, _now);
    if (dateError != null) {
      setState(() => _error = dateError);
      return;
    }
    final value = _isSleep
        ? HealthValidators.sleepMinutes(_hours.text, _minutes.text).toDouble()
        : HealthValidators.parse(_value.text)!;
    final repo = ref.read(healthRepositoryProvider);
    final initial = widget.initial;

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_type.isDailyTotal) {
        await repo.upsertDailyTotal(
          type: _type,
          day: day,
          value: value,
          unit: _spec.unit,
        );
      } else if (initial == null) {
        await repo.addMetric(
          type: _type,
          value: value,
          unit: _spec.unit,
          measuredAt: _measuredAt(day),
        );
      } else {
        await repo.updateMetric(
          initial.id,
          value: value,
          unit: _spec.unit,
          measuredAt: _measuredAt(day),
        );
      }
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

  Future<void> _delete(HealthMetric existing) async {
    final ok = await confirmDestructive(
      context,
      title: 'Delete entry?',
      message:
          '${_spec.formatRecord(existing)} on '
          '${formatShortDate(existing.measuredAt, today: _now)} will be '
          'removed.',
      confirmLabel: 'Delete',
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(healthRepositoryProvider).deleteMetric(existing.id);
      if (mounted) Navigator.of(context).pop();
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
    final records = ref.watch(healthMetricsProvider(_type));
    ref.listen(healthMetricsProvider(_type), (_, next) {
      next.whenData(_maybePrefill);
    });
    // The first data event may already have arrived.
    if (_type.isDailyTotal && _prefilledDay == null && records.hasValue) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _maybePrefill(records.requireValue);
      });
    }

    final existing = records.hasValue ? _existing(records.requireValue) : null;
    final name = _spec.title.toLowerCase();
    final day = _day;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          existing != null ? 'Edit $name' : 'Log $name',
          style: text.titleMedium,
        ),
        const SizedBox(height: AppSpacing.lg),
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_isSleep)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _hours,
                        autofocus: true,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(labelText: 'Hours'),
                        validator: (_) =>
                            HealthValidators.sleep(_hours.text, _minutes.text),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: TextFormField(
                        controller: _minutes,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(labelText: 'Minutes'),
                      ),
                    ),
                  ],
                )
              else
                TextFormField(
                  controller: _value,
                  autofocus: true,
                  keyboardType: TextInputType.numberWithOptions(
                    decimal: _spec.allowDecimal,
                  ),
                  decoration: InputDecoration(labelText: _spec.fieldLabel),
                  validator: (v) => HealthValidators.forType(_type)(v ?? ''),
                ),
              const SizedBox(height: AppSpacing.md),
              OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.calendar_today_outlined, size: 18),
                label: Text(
                  '${_isSleep ? 'Woke up' : 'For'} '
                  '${relativeDayLabel(day, _now).toLowerCase()}',
                ),
              ),
              if (_type.isDailyTotal) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  existing != null
                      ? 'You already logged this day. Saving updates it.'
                      : 'One manual entry per day. Saving again updates it.',
                  style: text.bodySmall,
                ),
              ],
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
          child: Text(existing != null ? 'Save changes' : 'Save'),
        ),
        if (existing != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: p.danger),
            onPressed: _saving ? null : () => _delete(existing),
            child: const Text('Delete entry'),
          ),
      ],
    );
  }
}
