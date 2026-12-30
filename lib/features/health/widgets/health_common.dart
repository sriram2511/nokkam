import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../domain/models/health_metric.dart';
import '../../dashboard/widgets/dashboard_primitives.dart';

/// Marks whether a record was typed in or came from a provider.
class SourceBadge extends StatelessWidget {
  const SourceBadge({super.key, required this.source});

  final MetricSource source;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final imported = source != MetricSource.manual;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: imported ? p.primary.withValues(alpha: 0.14) : p.muted,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        imported ? 'Imported' : 'Manual',
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          fontSize: 11,
          color: imported ? p.primary : p.textSecondary,
        ),
      ),
    );
  }
}

/// Card with a header and body, matching the dashboard sections.
class HealthCard extends StatelessWidget {
  const HealthCard({
    super.key,
    required this.child,
    this.title,
    this.actionLabel,
    this.onAction,
    this.onTap,
  });

  final String? title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DashboardCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            SectionHeader(
              title: title!,
              actionLabel: actionLabel,
              onAction: onAction,
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          child,
        ],
      ),
    );
  }
}

/// Renders loading, error and data states for an [AsyncValue].
class AsyncSection<T> extends StatelessWidget {
  const AsyncSection({
    super.key,
    required this.value,
    required this.builder,
    this.onRetry,
    this.loadingHeight = 80,
  });

  final AsyncValue<T> value;
  final Widget Function(T data) builder;
  final VoidCallback? onRetry;
  final double loadingHeight;

  @override
  Widget build(BuildContext context) {
    // Keep showing the previous value while a refresh is in flight.
    if (value.hasValue) return builder(value.requireValue);
    if (value.hasError) {
      return InlineError(message: "Couldn't load this data.", onRetry: onRetry);
    }
    return SectionLoading(height: loadingHeight);
  }
}

/// Label and value, used in grids of figures.
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.caption,
    this.icon,
    this.onTap,
    this.badge,
  });

  final String label;
  final String value;
  final String? caption;
  final IconData? icon;
  final VoidCallback? onTap;
  final MetricSource? badge;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final empty = value == '--';
    return Semantics(
      button: onTap != null,
      label: '$label, ${empty ? 'no data' : value}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            border: Border.all(color: p.border),
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 16, color: p.textSecondary),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(
                      label,
                      style: text.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.titleMedium?.copyWith(
                  fontSize: 20,
                  color: empty ? p.textSecondary : p.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  if (badge != null) ...[
                    SourceBadge(source: badge!),
                    const SizedBox(width: 6),
                  ],
                  if (caption != null)
                    Expanded(
                      child: Text(
                        caption!,
                        style: text.labelMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Two-column grid of [StatTile]s that sizes to its content.
class StatGrid extends StatelessWidget {
  const StatGrid({super.key, required this.tiles});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < tiles.length; i += 2) {
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: tiles[i]),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: i + 1 < tiles.length ? tiles[i + 1] : const SizedBox(),
              ),
            ],
          ),
        ),
      );
      if (i + 2 < tiles.length) rows.add(const SizedBox(height: AppSpacing.md));
    }
    return Column(children: rows);
  }
}

/// Reminder shown on pages that display health figures.
class HealthDisclaimer extends StatelessWidget {
  const HealthDisclaimer({super.key});

  @override
  Widget build(BuildContext context) {
    return Text(
      'For personal tracking only. NOKKAM does not diagnose conditions or '
      'give medical advice. Talk to a health professional about your health.',
      style: Theme.of(context).textTheme.labelMedium,
    );
  }
}

/// Selected-state chips used to switch between metrics or ranges.
class ChoiceRow<T> extends StatelessWidget {
  const ChoiceRow({
    super.key,
    required this.options,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
  });

  final List<T> options;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        for (final o in options)
          ChoiceChip(
            label: Text(labelOf(o)),
            selected: o == selected,
            onSelected: (_) => onSelected(o),
          ),
      ],
    );
  }
}
