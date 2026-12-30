import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/router/app_routes.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_tokens.dart';
import '../../data/providers.dart';
import '../../domain/models/ai.dart';
import '../../domain/services/ai_provider.dart';
import '../shell/nokkam_drawer.dart';
import 'providers/ai_providers.dart';
import 'widgets/ai_privacy.dart';
import 'widgets/ai_widgets.dart';

/// Ask questions about your own data. AI is off until you turn it on, and
/// external requests need your consent first.
class AiAssistantPage extends ConsumerStatefulWidget {
  const AiAssistantPage({super.key});

  @override
  ConsumerState<AiAssistantPage> createState() => _AiAssistantPageState();
}

class _AiAssistantPageState extends ConsumerState<AiAssistantPage> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _send() {
    final q = _input.text.trim();
    if (q.isEmpty || ref.read(aiChatControllerProvider).busy) return;
    _input.clear();
    ref.read(aiChatControllerProvider.notifier).ask(q);
  }

  Future<void> _review(AiRequest request) async {
    final provider = ref.read(activeAiProviderProvider);
    final send = await showAiDataSheet(
      context,
      payload: request.toPrettyJson(),
      external: provider?.isExternal ?? true,
      destination: aiDestination(ref),
      categories: request.context.categories,
      review: true,
    );
    if (!mounted) return;
    final chat = ref.read(aiChatControllerProvider.notifier);
    if (send == true) {
      await chat.confirmReview();
    } else {
      chat.cancelReview();
    }
  }

  Future<void> _clear(int id, String title) async {
    final ok = await confirmDeleteConversation(context, title);
    if (ok) {
      await ref.read(aiChatControllerProvider.notifier).deleteConversation(id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final settings = ref.watch(aiSettingsProvider);
    final provider = ref.watch(activeAiProviderProvider);
    final currentId = ref.watch(currentAiConversationIdProvider);
    final conversations = ref.watch(aiConversationsProvider).value ?? const [];

    // Open the review when a request is waiting for approval.
    ref.listen(aiChatControllerProvider, (prev, next) {
      final pending = next.pending;
      if (next.phase == AiPhase.review &&
          prev?.phase != AiPhase.review &&
          pending != null) {
        _review(pending.request);
      }
    });

    final enabled = settings.value?.enabled ?? false;
    final title = conversations
        .where((c) => c.id == currentId)
        .map((c) => c.title)
        .firstOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('AI Assistant'),
            if (provider?.id == mockAiProviderId) ...[
              const SizedBox(width: AppSpacing.sm),
              const MockBadge(),
            ],
            if (provider?.id == geminiAiProviderId) ...[
              const SizedBox(width: AppSpacing.sm),
              const GeminiBadge(),
            ],
          ],
        ),
        shape: Border(bottom: BorderSide(color: p.border)),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'More',
            onSelected: (v) {
              switch (v) {
                case 'new':
                  ref
                      .read(aiChatControllerProvider.notifier)
                      .startNewConversation();
                case 'list':
                  showAiConversationsSheet(context);
                case 'clear':
                  if (currentId != null) {
                    _clear(currentId, title ?? 'Conversation');
                  }
                case 'settings':
                  showAiSettingsSheet(context);
              }
            },
            itemBuilder: (_) => [
              if (enabled) ...[
                const PopupMenuItem(
                  value: 'new',
                  child: Text('New conversation'),
                ),
                const PopupMenuItem(
                  value: 'list',
                  child: Text('Conversations'),
                ),
                PopupMenuItem(
                  value: 'clear',
                  enabled: currentId != null,
                  child: const Text('Clear conversation'),
                ),
              ],
              const PopupMenuItem(
                value: 'settings',
                child: Text('AI settings'),
              ),
            ],
          ),
        ],
      ),
      drawer: const NokkamDrawer(current: AppRoute.aiAssistant),
      body: settings.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => _Message(
          icon: Icons.error_outline,
          title: "Couldn't load AI settings",
          body: 'Your data is safe. Try again.',
          action: 'Retry',
          onAction: () => ref.invalidate(aiSettingsProvider),
        ),
        data: (s) {
          if (provider == null) {
            return _Message(
              icon: Icons.cloud_off_outlined,
              title: 'AI is not set up',
              body: geminiSetupNote(ref.read(geminiConfigProvider)),
            );
          }
          if (!s.enabled) {
            return _Message(
              icon: Icons.auto_awesome_outlined,
              title: 'AI Assistant is off',
              body: provider.isExternal
                  ? 'Ask questions about your own data. To answer, a short '
                        'summary of the data your question needs is sent to '
                        'an AI service. This stays off until you agree.'
                  : 'Development mock. It answers on this device and sends '
                        'nothing anywhere.',
              action: 'Turn on',
              onAction: () => askAiConsent(context, ref),
              secondary: 'What is sent',
              onSecondary: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => const AiConsentPage(readOnly: true),
                ),
              ),
            );
          }
          if (provider.isExternal && !s.hasExternalConsent) {
            return _Message(
              icon: Icons.privacy_tip_outlined,
              title: 'Your consent is needed',
              body:
                  'External AI requests need your agreement. Nothing is sent '
                  'until you agree.',
              action: 'Review and agree',
              onAction: () => askAiConsent(context, ref),
            );
          }
          return _Chat(input: _input, onSend: _send);
        },
      ),
    );
  }
}

class _Chat extends ConsumerWidget {
  const _Chat({required this.input, required this.onSend});

  final TextEditingController input;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chat = ref.watch(aiChatControllerProvider);
    final notifier = ref.read(aiChatControllerProvider.notifier);
    final messages = ref.watch(aiMessagesProvider);
    final provider = ref.watch(activeAiProviderProvider);
    final external = provider?.isExternal ?? true;

    final list = messages.value ?? const <AiChatMessage>[];
    final empty =
        list.isEmpty &&
        !chat.busy &&
        chat.clarification == null &&
        chat.failure == null;

    // The list is reversed, so the newest item is built first (at the bottom).
    final tail = <Widget>[
      if (chat.busy && chat.phase != AiPhase.review)
        AiBusyRow(phase: chat.phase),
      if (chat.failure != null)
        AiErrorBanner(
          failure: chat.failure!,
          onDismiss: notifier.dismissFailure,
          onRetry: chat.failed == null ? null : notifier.retry,
        ),
      if (chat.clarification != null)
        AiClarificationCard(
          clarification: chat.clarification!,
          onTopic: (t) => notifier.answerClarification(topic: t),
          onPeriod: (k) => notifier.answerClarification(period: k),
          onDismiss: notifier.dismissClarification,
        ),
    ];
    final items = <Widget>[
      ...tail,
      for (final m in list.reversed)
        AiMessageBubble(
          message: m,
          onShowData: m.payload == null
              ? null
              : () => showAiDataSheet(
                  context,
                  payload: m.payload!,
                  external: !m.isMock,
                  destination: aiDestination(ref),
                ),
        ),
    ];

    return Column(
      children: [
        Expanded(
          child: messages.hasError
              ? _Message(
                  icon: Icons.error_outline,
                  title: "Couldn't load this conversation",
                  body: 'Your data is safe. Try again.',
                  action: 'Retry',
                  onAction: () => ref.invalidate(aiMessagesProvider),
                )
              : empty
              ? ListView(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  children: [
                    AiExamples(onPick: (q) => input.text = q),
                    const SizedBox(height: AppSpacing.xl),
                    _PrivacyNote(external: external),
                  ],
                )
              : ListView.separated(
                  reverse: true,
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  itemCount: items.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpacing.md),
                  itemBuilder: (_, i) => items[i],
                ),
        ),
        AiComposer(controller: input, enabled: !chat.busy, onSend: onSend),
      ],
    );
  }
}

class _PrivacyNote extends StatelessWidget {
  const _PrivacyNote({required this.external});
  final bool external;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.lock_outline, size: 16, color: p.textSecondary),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            external
                ? 'Each question sends only the figures it needs, never notes, '
                      'food or book names, or your full history. You can see '
                      'the exact data before it is sent.'
                : 'Mock mode: answers are built on this device. Nothing is '
                      'sent.',
            style: text.bodySmall?.copyWith(color: p.textSecondary),
          ),
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.body,
    this.action,
    this.onAction,
    this.secondary,
    this.onSecondary,
  });

  final IconData icon;
  final String title;
  final String body;
  final String? action;
  final VoidCallback? onAction;
  final String? secondary;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: p.textSecondary),
            const SizedBox(height: AppSpacing.md),
            Text(title, style: text.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.sm),
            Text(
              body,
              style: text.bodyMedium?.copyWith(color: p.textSecondary),
              textAlign: TextAlign.center,
            ),
            if (action != null) ...[
              const SizedBox(height: AppSpacing.lg),
              FilledButton(onPressed: onAction, child: Text(action!)),
            ],
            if (secondary != null)
              TextButton(onPressed: onSecondary, child: Text(secondary!)),
          ],
        ),
      ),
    );
  }
}
