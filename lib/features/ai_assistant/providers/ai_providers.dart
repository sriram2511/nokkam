import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart';
import '../../../domain/models/ai.dart';
import '../../../domain/services/ai_assistant_service.dart';
import '../../../domain/services/ai_provider.dart';

final aiSettingsProvider = StreamProvider<AiSettings>(
  (ref) => ref.watch(aiSettingsRepositoryProvider).watch(),
);

/// The provider that would answer now, or null when none is usable in this
/// build (for example, a release build with no backend URL).
final activeAiProviderProvider = Provider<AiProvider?>((ref) {
  final settings = ref.watch(aiSettingsProvider).value ?? const AiSettings();
  return ref.watch(aiProviderRegistryProvider).resolve(settings.providerId);
});

final aiConversationsProvider = StreamProvider<List<AiConversation>>(
  (ref) => ref.watch(aiConversationRepositoryProvider).watchConversations(),
);

/// What the chat is waiting for.
enum AiPhase {
  idle,

  /// Routing the question and reading local data.
  preparing,

  /// The exact payload is shown and the user has not confirmed it.
  review,

  /// Waiting for the provider.
  sending,
}

/// A request that is ready to review.
class AiPending {
  const AiPending({required this.request});
  final AiRequest request;
}

/// A question that needs a topic or period before anything is built.
class AiClarification {
  const AiClarification({required this.question, required this.clarify});
  final String question;
  final AiRouteClarify clarify;
}

/// A request that failed after the question was saved. Retrying sends the
/// same payload again.
class AiFailedAttempt {
  const AiFailedAttempt({
    required this.request,
    required this.conversationId,
    required this.failure,
  });
  final AiRequest request;
  final int conversationId;
  final AiFailure failure;
}

class AiChatState {
  const AiChatState({
    this.conversationId,
    this.draft = false,
    this.phase = AiPhase.idle,
    this.pending,
    this.clarification,
    this.failure,
    this.failed,
  });

  /// The conversation the user chose, if any.
  final int? conversationId;

  /// True after "New conversation", until the first message is saved.
  final bool draft;
  final AiPhase phase;
  final AiPending? pending;
  final AiClarification? clarification;

  /// The last error to show, with or without a retry.
  final AiFailure? failure;
  final AiFailedAttempt? failed;

  bool get busy => phase != AiPhase.idle;

  AiChatState copyWith({
    int? conversationId,
    bool? draft,
    AiPhase? phase,
    AiPending? pending,
    AiClarification? clarification,
    AiFailure? failure,
    AiFailedAttempt? failed,
    bool clearPending = false,
    bool clearClarification = false,
    bool clearFailure = false,
  }) => AiChatState(
    conversationId: conversationId ?? this.conversationId,
    draft: draft ?? this.draft,
    phase: phase ?? this.phase,
    pending: clearPending ? null : (pending ?? this.pending),
    clarification: clearClarification
        ? null
        : (clarification ?? this.clarification),
    failure: clearFailure ? null : (failure ?? this.failure),
    failed: clearFailure ? null : (failed ?? this.failed),
  );
}

/// Runs a question from the text box to a saved reply. It holds no widgets.
class AiChatController extends Notifier<AiChatState> {
  @override
  AiChatState build() => const AiChatState();

  AiAssistantService get _service => ref.read(aiAssistantServiceProvider);

  /// Asks [question]. [topic] and [period] come from a clarification.
  Future<void> ask(
    String question, {
    AiTopic? topic,
    AiPeriodKind? period,
  }) async {
    if (state.busy) return;
    state = state.copyWith(
      phase: AiPhase.preparing,
      clearPending: true,
      clearClarification: true,
      clearFailure: true,
    );
    try {
      final prepared = await _service.prepare(
        question,
        topic: topic,
        period: period,
      );
      switch (prepared) {
        case AiNeedsChoice(:final clarify):
          state = state.copyWith(
            phase: AiPhase.idle,
            clarification: AiClarification(
              question: question.trim(),
              clarify: clarify,
            ),
          );
        case AiPrepared(:final request):
          final settings = await ref.read(aiSettingsRepositoryProvider).read();
          final provider = _service.activeProvider(settings);
          if (provider != null &&
              provider.isExternal &&
              settings.reviewBeforeSend) {
            state = state.copyWith(
              phase: AiPhase.review,
              pending: AiPending(request: request),
            );
          } else {
            await _dispatch(request);
          }
      }
    } on AiFailure catch (f) {
      state = state.copyWith(phase: AiPhase.idle, failure: f);
    }
  }

  /// The user approved the payload shown in the review.
  Future<void> confirmReview() async {
    final pending = state.pending;
    if (state.phase != AiPhase.review || pending == null) return;
    state = state.copyWith(clearPending: true);
    await _dispatch(pending.request);
  }

  /// The user cancelled the review. Nothing is saved or sent.
  void cancelReview() {
    state = state.copyWith(phase: AiPhase.idle, clearPending: true);
  }

  /// Sends the failed request again. The question is not saved twice.
  Future<void> retry() async {
    final failed = state.failed;
    if (state.busy || failed == null) return;
    state = state.copyWith(phase: AiPhase.sending, clearFailure: true);
    await _deliver(failed.request, failed.conversationId);
  }

  void dismissFailure() => state = state.copyWith(clearFailure: true);

  void dismissClarification() =>
      state = state.copyWith(clearClarification: true);

  /// Picks a topic or period for the question that needed one. Anything the
  /// user already chose is kept: ask again with the new choice.
  Future<void> answerClarification({AiTopic? topic, AiPeriodKind? period}) {
    final c = state.clarification;
    if (c == null) return Future.value();
    return ask(c.question, topic: topic, period: period);
  }

  void startNewConversation() {
    if (state.busy) return;
    state = const AiChatState(draft: true);
  }

  void selectConversation(int id) {
    if (state.busy) return;
    state = AiChatState(conversationId: id);
  }

  /// Deletes one conversation and its messages. Others are not touched.
  Future<void> deleteConversation(int id) async {
    if (state.busy) return;
    await ref.read(aiConversationRepositoryProvider).deleteConversation(id);
    state = const AiChatState(draft: true);
  }

  Future<void> _dispatch(AiRequest request) async {
    state = state.copyWith(phase: AiPhase.sending);
    final repo = ref.read(aiConversationRepositoryProvider);
    final int id;
    try {
      id =
          ref.read(currentAiConversationIdProvider) ??
          await repo.createConversation(_titleOf(request.question));
      state = state.copyWith(conversationId: id, draft: false);

      final settings = await ref.read(aiSettingsRepositoryProvider).read();
      await repo.addMessage(
        conversationId: id,
        role: AiRole.user,
        body: request.question,
        providerId: _service.activeProvider(settings)?.id,
        payload: request.toPrettyJson(),
      );
    } on Object {
      state = state.copyWith(
        phase: AiPhase.idle,
        failure: const AiFailure(AiFailureKind.unknown, detail: 'save'),
      );
      return;
    }
    await _deliver(request, id);
  }

  Future<void> _deliver(AiRequest request, int id) async {
    final repo = ref.read(aiConversationRepositoryProvider);
    try {
      final result = await _service.send(request);
      await repo.addMessage(
        conversationId: id,
        role: AiRole.assistant,
        body: result.reply.summary,
        providerId: result.providerId,
        details: AiMessageDetails(
          reply: result.reply,
          dataNotes: request.context.dataNotes,
          periodLabel: request.context.period.kind.label,
          periodAssumed: request.context.period.assumed,
        ),
      );
      state = state.copyWith(phase: AiPhase.idle, clearFailure: true);
    } on AiFailure catch (f) {
      state = state.copyWith(
        phase: AiPhase.idle,
        failure: f,
        failed: f.canRetry
            ? AiFailedAttempt(request: request, conversationId: id, failure: f)
            : null,
      );
    }
  }

  static String _titleOf(String question) {
    final q = question.trim().replaceAll(RegExp(r'\s+'), ' ');
    return q.length <= 48 ? q : '${q.substring(0, 48)}...';
  }
}

final aiChatControllerProvider =
    NotifierProvider<AiChatController, AiChatState>(AiChatController.new);

/// The conversation being shown: the one the user chose, otherwise the
/// newest. Null for a new, empty conversation.
final currentAiConversationIdProvider = Provider<int?>((ref) {
  final chat = ref.watch(aiChatControllerProvider);
  final list = ref.watch(aiConversationsProvider).value ?? const [];
  if (chat.draft) return null;
  final chosen = chat.conversationId;
  if (chosen != null) return chosen;
  return list.isEmpty ? null : list.first.id;
});

final aiMessagesProvider = StreamProvider.autoDispose<List<AiChatMessage>>((
  ref,
) {
  final id = ref.watch(currentAiConversationIdProvider);
  if (id == null) return Stream.value(const []);
  return ref.watch(aiConversationRepositoryProvider).watchMessages(id);
});
