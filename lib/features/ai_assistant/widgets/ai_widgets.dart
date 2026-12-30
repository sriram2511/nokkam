import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../domain/models/ai.dart';
import '../providers/ai_providers.dart';

/// Shown next to the title whenever the development mock is the active
/// provider, so a mock answer is never mistaken for a real one.
class MockBadge extends StatelessWidget {
  const MockBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: p.danger.withValues(alpha: 0.12),
        border: Border.all(color: p.danger),
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Text(
        'MOCK',
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: p.danger, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// Shown on the header whenever the Gemini provider is active. It states the
/// free-tier-only rule where the user sees it.
class GeminiBadge extends StatelessWidget {
  const GeminiBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: p.border),
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Text(
        'GEMINI · FREE TIER',
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: p.textSecondary, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class AiMessageBubble extends StatelessWidget {
  const AiMessageBubble({super.key, required this.message, this.onShowData});

  final AiChatMessage message;

  /// Opens the data that was (or would have been) sent for this question.
  final VoidCallback? onShowData;

  @override
  Widget build(BuildContext context) {
    return message.role == AiRole.user
        ? _UserBubble(message: message, onShowData: onShowData)
        : _AssistantBubble(message: message);
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({required this.message, this.onShowData});
  final AiChatMessage message;
  final VoidCallback? onShowData;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.82,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: p.primary,
                borderRadius: BorderRadius.circular(AppRadius.lg),
              ),
              child: Text(
                message.body,
                style: text.bodyMedium?.copyWith(color: p.onPrimary),
              ),
            ),
            if (message.payload != null && onShowData != null)
              TextButton.icon(
                onPressed: onShowData,
                icon: const Icon(Icons.visibility_outlined, size: 16),
                label: Text(message.isMock ? 'Data used' : 'Data sent'),
              ),
          ],
        ),
      ),
    );
  }
}

class _AssistantBubble extends StatelessWidget {
  const _AssistantBubble({required this.message});
  final AiChatMessage message;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final reply = message.details.reply;
    final facts = reply?.facts ?? const <String>[];
    final suggestions = reply?.suggestions ?? const <String>[];
    // The app's own notes come first and are never left out, even if the
    // provider did not repeat them.
    final limits = <String>{
      ...message.details.dataNotes,
      ...?reply?.limitations,
    }.toList();
    final period = message.details.periodLabel;

    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.92,
        ),
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: p.surface,
            border: Border.all(color: p.border),
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (message.isMock) ...[
                const MockBadge(),
                const SizedBox(height: AppSpacing.sm),
              ],
              if (period != null) ...[
                Text(
                  'PERIOD: ${period.toUpperCase()}'
                  '${message.details.periodAssumed ? ' (ASSUMED)' : ''}',
                  style: text.labelSmall?.copyWith(color: p.textSecondary),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              SelectableText(message.body, style: text.bodyMedium),
              _Section(title: 'FACTS FROM YOUR DATA', items: facts),
              _Section(title: 'SUGGESTIONS', items: suggestions),
              _Section(title: 'DATA LIMITS', items: limits),
              const SizedBox(height: AppSpacing.md),
              Text(
                'AI can be wrong. This is not medical advice.',
                style: text.bodySmall?.copyWith(color: p.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.items});
  final String title;
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: text.labelSmall?.copyWith(color: p.textSecondary)),
          const SizedBox(height: AppSpacing.xs),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('\u2022  '),
                  Expanded(child: SelectableText(item, style: text.bodyMedium)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A line with a spinner, shown while the app reads data or waits.
class AiBusyRow extends StatelessWidget {
  const AiBusyRow({super.key, required this.phase});
  final AiPhase phase;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final label = phase == AiPhase.sending
        ? 'Waiting for the answer...'
        : 'Reading your data...';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: AppSpacing.md),
          Text(label, style: text.bodyMedium),
        ],
      ),
    );
  }
}

class AiErrorBanner extends StatelessWidget {
  const AiErrorBanner({
    super.key,
    required this.failure,
    required this.onDismiss,
    this.onRetry,
  });

  final AiFailure failure;
  final VoidCallback onDismiss;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: p.danger.withValues(alpha: 0.08),
        border: Border.all(color: p.danger.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline, color: p.danger, size: 20),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Text(failure.message, style: text.bodyMedium)),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              spacing: AppSpacing.sm,
              children: [
                TextButton(onPressed: onDismiss, child: const Text('Dismiss')),
                if (onRetry != null)
                  FilledButton(
                    onPressed: onRetry,
                    child: const Text('Try again'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks the user for the topic or period the router could not decide.
class AiClarificationCard extends StatelessWidget {
  const AiClarificationCard({
    super.key,
    required this.clarification,
    required this.onTopic,
    required this.onPeriod,
    required this.onDismiss,
  });

  final AiClarification clarification;
  final ValueChanged<AiTopic> onTopic;
  final ValueChanged<AiPeriodKind> onPeriod;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final c = clarification.clarify;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: p.muted,
        border: Border.all(color: p.border),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(c.message, style: text.bodyMedium),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final t in c.topicOptions)
                ActionChip(label: Text(t.label), onPressed: () => onTopic(t)),
              for (final k in c.periodOptions)
                ActionChip(label: Text(k.label), onPressed: () => onPeriod(k)),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: onDismiss,
              child: const Text('Cancel'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Example questions shown in an empty conversation.
class AiExamples extends StatelessWidget {
  const AiExamples({super.key, required this.onPick});
  final ValueChanged<String> onPick;

  static const questions = [
    'How has my weight changed this month?',
    'How consistent was my reading this week?',
    'Which habits am I missing most often?',
    'How much protein did I consume today?',
    'How has my sleep changed?',
    'Summarise my progress this week.',
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Ask about your own data', style: text.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Answers use only your stored figures. If something is missing, '
          'the reply says so.',
          style: text.bodySmall?.copyWith(color: p.textSecondary),
        ),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final q in questions)
              ActionChip(label: Text(q), onPressed: () => onPick(q)),
          ],
        ),
      ],
    );
  }
}

class AiComposer extends StatelessWidget {
  const AiComposer({
    super.key,
    required this.controller,
    required this.enabled,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(top: BorderSide(color: p.border)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                enabled: enabled,
                minLines: 1,
                maxLines: 4,
                maxLength: aiMaxQuestionLength,
                buildCounter: (
                  _, {
                  required currentLength,
                  required isFocused,
                  maxLength,
                }) => null,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => onSend(),
                decoration: const InputDecoration(
                  hintText: 'Ask about your data',
                  border: InputBorder.none,
                ),
              ),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) => IconButton(
                tooltip: 'Send',
                onPressed: enabled && value.text.trim().isNotEmpty
                    ? onSend
                    : null,
                icon: const Icon(Icons.send_outlined),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
