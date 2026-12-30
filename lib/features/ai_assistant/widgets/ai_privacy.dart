import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/ai/gemini_ai_provider.dart';
import '../../../data/providers.dart';
import '../../../domain/models/ai.dart';
import '../../../domain/services/ai_provider.dart';
import '../providers/ai_providers.dart';

/// The destination shown to the user: Google for Gemini, otherwise the backend
/// host, or a plain note.
String aiDestination(WidgetRef ref) {
  if (ref.read(activeAiProviderProvider)?.id == geminiAiProviderId) {
    return 'Google Gemini API (generativelanguage.googleapis.com)';
  }
  final host = ref.read(aiBackendConfigProvider).endpoint?.host;
  return host ?? 'the configured AI backend';
}

/// Plain status of the Gemini key and model in this build. It never shows
/// the key.
String geminiSetupNote(GeminiConfig c) {
  if (!c.hasKey) {
    return 'Gemini is not set up in this build: no API key was included when '
        'the app was built.';
  }
  if (!c.hasValidKey) {
    return 'Gemini is not set up: the API key in this build has an invalid '
        'format. Check GEMINI_API_KEY in .env and build again.';
  }
  if (!c.hasValidModel) {
    return 'Gemini is not set up: the model name in the app is invalid.';
  }
  return 'Gemini is set up. Free tier only: free-tier limits apply, and this '
      'app never turns on billing or uses a paid model.';
}

/// Explains what is sent, what is not, and where it goes. With [readOnly]
/// false it also asks for consent and returns true only if the user agrees.
class AiConsentPage extends ConsumerWidget {
  const AiConsentPage({super.key, this.readOnly = false});

  final bool readOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final provider = ref.watch(activeAiProviderProvider);
    final external = provider?.isExternal ?? true;
    final gemini = provider?.id == geminiAiProviderId;
    final keyNote = gemini
        ? 'The Gemini API key is built into this app from a local file. '
              'Anyone who extracts it from the app file can use it.'
        : 'The app holds no AI key. The backend does.';

    Widget heading(String t) => Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xl, bottom: AppSpacing.sm),
      child: Text(t, style: text.labelSmall?.copyWith(color: p.textSecondary)),
    );

    Widget bullets(List<String> items) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final i in items)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('\u2022  '),
                Expanded(child: Text(i, style: text.bodyMedium)),
              ],
            ),
          ),
      ],
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(readOnly ? 'Privacy' : 'Before you turn on AI'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  Text(
                    external
                        ? 'The assistant answers by sending a short summary of '
                              'your data to an AI service. That is the only way '
                              'it can answer, so please read what is sent.'
                        : 'This is the development mock. It answers on this '
                              'device and sends nothing anywhere.',
                    style: text.bodyMedium,
                  ),
                  heading('WHERE IT GOES'),
                  Text(
                    external
                        ? 'To ${aiDestination(ref)}, only when you send a '
                              'question. $keyNote'
                        : 'Nowhere. The mock never uses the network.',
                    style: text.bodyMedium,
                  ),
                  heading('WHAT IS SENT WITH EACH QUESTION'),
                  bullets([
                    'Your question, exactly as you typed it.',
                    'Totals and averages for only the topics your question is '
                        'about, for the date range it names.',
                    'Today\'s date and that date range.',
                    'Habit names, only when you ask about habits.',
                  ]),
                  heading('TOPICS THE ASSISTANT CAN USE'),
                  bullets([
                    for (final t in AiTopic.values)
                      '${t.label}: ${t.description}.',
                  ]),
                  heading('NEVER SENT'),
                  bullets([
                    'Notes, food names, book titles and authors, app names, '
                        'and goal titles.',
                    'Your full history or raw records.',
                    'Areas your question is not about.',
                    'Your name, account, device or location.',
                  ]),
                  heading('YOUR CONTROL'),
                  bullets([
                    'You see the exact data before each request is sent '
                        '(you can switch this off in AI settings).',
                    'If a question is unclear, nothing is sent. The app asks '
                        'you to choose a topic.',
                    'Turning AI off stops all requests and withdraws this '
                        'consent.',
                    'Conversations stay on this device. You can delete them '
                        'at any time.',
                  ]),
                  if (gemini) ...[
                    heading('FREE TIER ONLY'),
                    bullets([
                      'This app uses only the Gemini API free tier. It never '
                          'turns on billing, paid models or paid tools.',
                      'On the free tier, Google may use your questions and the '
                          'answers to improve its products.',
                      'Free-tier limits apply. When one is reached, the app '
                          'shows a message and you can try again later. It '
                          'does not switch to another model or provider.',
                    ]),
                  ],
                  heading('LIMITS'),
                  Text(
                    'Replies can be wrong. They are not medical advice. The '
                    'assistant cannot change your data.',
                    style: text.bodyMedium,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: readOnly
                  ? SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        child: const Text('Close'),
                      ),
                    )
                  : Column(
                      children: [
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: () => Navigator.of(context).pop(true),
                            child: Text(
                              external
                                  ? 'I agree, turn on AI'
                                  : 'Turn on the mock',
                            ),
                          ),
                        ),
                        SizedBox(
                          width: double.infinity,
                          child: TextButton(
                            onPressed: () => Navigator.of(context).pop(false),
                            child: const Text('Not now'),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks for consent and, if given, turns AI on. Returns whether AI is now on.
Future<bool> askAiConsent(BuildContext context, WidgetRef ref) async {
  final provider = ref.read(activeAiProviderProvider);
  final repo = ref.read(aiSettingsRepositoryProvider);
  final agreed = await Navigator.of(context)
      .push<bool>(MaterialPageRoute(builder: (_) => const AiConsentPage()));
  if (agreed != true) return false;
  await repo.enable(
    externalConsentVersion: (provider?.isExternal ?? false)
        ? aiConsentVersion
        : null,
  );
  return true;
}

/// The exact payload, with a plain summary above it. With [review] true it
/// asks the user to send or cancel and returns the choice.
Future<bool?> showAiDataSheet(
  BuildContext context, {
  required String payload,
  required bool external,
  required String destination,
  List<String> categories = const [],
  bool review = false,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    isDismissible: !review,
    enableDrag: !review,
    builder: (_) => _DataSheet(
      payload: payload,
      external: external,
      destination: destination,
      categories: categories,
      review: review,
    ),
  );
}

class _DataSheet extends StatelessWidget {
  const _DataSheet({
    required this.payload,
    required this.external,
    required this.destination,
    required this.categories,
    required this.review,
  });

  final String payload;
  final bool external;
  final String destination;
  final List<String> categories;
  final bool review;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final title = review
        ? 'Review before sending'
        : (external ? 'Data sent' : 'Data used (not sent anywhere)');
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        children: [
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                0,
                AppSpacing.lg,
                AppSpacing.lg,
              ),
              children: [
                Text(title, style: text.titleMedium),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  external
                      ? (review
                            ? 'This is exactly what will be sent to '
                                  '$destination.'
                            : 'This was sent to $destination.')
                      : 'The mock answered on this device. Nothing was sent.',
                  style: text.bodySmall?.copyWith(color: p.textSecondary),
                ),
                if (categories.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    'WHAT IT CONTAINS',
                    style: text.labelSmall?.copyWith(color: p.textSecondary),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  for (final c in categories)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('\u2022  '),
                          Expanded(child: Text(c, style: text.bodyMedium)),
                        ],
                      ),
                    ),
                ],
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'EXACT PAYLOAD',
                  style: text.labelSmall?.copyWith(color: p.textSecondary),
                ),
                const SizedBox(height: AppSpacing.xs),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: p.muted,
                    border: Border.all(color: p.border),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: SelectableText(
                    payload,
                    style: text.bodySmall?.copyWith(fontFamily: 'monospace'),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: review
                ? Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.of(context).pop(false),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => Navigator.of(context).pop(true),
                          child: const Text('Send'),
                        ),
                      ),
                    ],
                  )
                : SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Close'),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// AI on/off, review before sending, provider choice and privacy details.
Future<void> showAiSettingsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _SettingsSheet(),
  );
}

class _SettingsSheet extends ConsumerWidget {
  const _SettingsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final settings = ref.watch(aiSettingsProvider).value ?? const AiSettings();
    final repo = ref.read(aiSettingsRepositoryProvider);
    final registry = ref.watch(aiProviderRegistryProvider);
    final active = ref.watch(activeAiProviderProvider);
    final usable = registry.usable;
    final geminiConfig = ref.watch(geminiConfigProvider);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('AI settings', style: text.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('AI Assistant'),
              subtitle: Text(
                settings.enabled
                    ? 'On. Turning it off stops all AI requests and withdraws '
                          'your consent.'
                    : 'Off. Nothing is sent.',
              ),
              value: settings.enabled,
              onChanged: active == null
                  ? null
                  : (on) async {
                      if (!on) {
                        await repo.disable();
                      } else {
                        await askAiConsent(context, ref);
                      }
                    },
            ),
            if (active?.isExternal ?? true)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Review data before sending'),
                subtitle: const Text(
                  'Shows the exact payload and asks before each request.',
                ),
                value: settings.reviewBeforeSend,
                onChanged: repo.setReviewBeforeSend,
              ),
            if (usable.length > 1) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                'PROVIDER',
                style: text.labelSmall?.copyWith(color: p.textSecondary),
              ),
              const SizedBox(height: AppSpacing.xs),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  for (final u in usable)
                    ButtonSegment(value: u.id, label: Text(u.displayName)),
                ],
                selected: {active?.id ?? usable.first.id},
                onSelectionChanged: (s) async {
                  final chosen = registry.byId(s.first);
                  await repo.setProviderId(s.first);
                  // Consent for external requests is separate from the mock.
                  if (chosen != null &&
                      chosen.isExternal &&
                      settings.enabled &&
                      !settings.hasExternalConsent &&
                      context.mounted) {
                    await askAiConsent(context, ref);
                  }
                },
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Text(
              active == null
                  ? 'No AI provider is set up in this version of the app.'
                  : 'Provider: ${active.displayName}'
                        '${active.isExternal ? ' (external)' : ' (on this device)'}',
              style: text.bodySmall?.copyWith(color: p.textSecondary),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              geminiSetupNote(geminiConfig),
              style: text.bodySmall?.copyWith(color: p.textSecondary),
            ),
            if (active?.id == geminiAiProviderId)
              Text(
                'Model: ${geminiConfig.model}',
                style: text.bodySmall?.copyWith(color: p.textSecondary),
              ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => const AiConsentPage(readOnly: true),
                ),
              ),
              icon: const Icon(Icons.privacy_tip_outlined),
              label: const Text('What is sent and what is not'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The saved conversations. Choosing one opens it. Each can be deleted.
Future<void> showAiConversationsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _ConversationsSheet(),
  );
}

class _ConversationsSheet extends ConsumerWidget {
  const _ConversationsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final list = ref.watch(aiConversationsProvider).value ?? const [];
    final current = ref.watch(currentAiConversationIdProvider);
    final chat = ref.read(aiChatControllerProvider.notifier);
    final now = ref.read(clockProvider)();

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: Text('Conversations', style: text.titleMedium),
            ),
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('New conversation'),
              onTap: () {
                chat.startNewConversation();
                Navigator.of(context).pop();
              },
            ),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Text(
                  'No saved conversations yet.',
                  style: text.bodyMedium,
                ),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final c in list)
                      ListTile(
                        selected: c.id == current,
                        title: Text(
                          c.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(relativeDayLabel(c.updatedAt, now)),
                        onTap: () {
                          chat.selectConversation(c.id);
                          Navigator.of(context).pop();
                        },
                        trailing: IconButton(
                          tooltip: 'Delete conversation',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            final ok = await confirmDeleteConversation(
                              context,
                              c.title,
                            );
                            if (ok) await chat.deleteConversation(c.id);
                          },
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Confirms deleting one conversation. Nothing else is deleted.
Future<bool> confirmDeleteConversation(
  BuildContext context,
  String title,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('Delete this conversation?'),
      content: Text(
        '"$title" and its messages will be removed from this device. Other '
        'conversations are not affected.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  return ok == true;
}
