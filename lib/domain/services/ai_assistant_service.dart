import '../../core/utils/date_utils.dart';
import '../models/ai.dart';
import 'ai_context_builder.dart';
import 'ai_provider.dart';
import 'ai_question_router.dart';

/// The result of preparing a question.
sealed class AiPreparation {
  const AiPreparation();
}

/// A request ready to review and send. Nothing has left the device yet.
class AiPrepared extends AiPreparation {
  const AiPrepared({required this.request, required this.plan});
  final AiRequest request;
  final AiRoutePlan plan;
}

/// The question was not clear enough. Nothing was built or sent.
class AiNeedsChoice extends AiPreparation {
  const AiNeedsChoice(this.clarify);
  final AiRouteClarify clarify;
}

class AiSendResult {
  const AiSendResult({required this.reply, required this.providerId});
  final AiReply reply;
  final String providerId;
}

/// The single path from a question to a provider. It knows nothing about
/// widgets.
///
/// Every request goes through [send], which reads the settings again right
/// before calling the provider. Turning AI off or withdrawing consent
/// therefore stops the next request, even one already prepared.
class AiAssistantService {
  AiAssistantService({
    required AiContextBuilder contextBuilder,
    required this._registry,
    required this._readSettings,
    required this._clock,
  }) : _builder = contextBuilder;

  final AiContextBuilder _builder;
  final AiProviderRegistry _registry;
  final Future<AiSettings> Function() _readSettings;
  final DateTime Function() _clock;

  /// The provider that would answer under [settings], or null when none can.
  AiProvider? activeProvider(AiSettings settings) =>
      _registry.resolve(settings.providerId);

  /// Routes the question and builds its request from local data. Throws
  /// [AiFailure] when AI is off or the question is not usable.
  Future<AiPreparation> prepare(
    String question, {
    AiTopic? topic,
    AiPeriodKind? period,
  }) async {
    await _authorise(await _readSettings(), checkConsent: false);
    final q = question.trim();
    if (q.isEmpty || q.length > aiMaxQuestionLength) {
      throw const AiFailure(
        AiFailureKind.badRequest,
        detail: 'question length',
      );
    }
    final route = AiQuestionRouter.route(q, topic: topic, period: period);
    switch (route) {
      case AiRouteClarify():
        return AiNeedsChoice(route);
      case AiRoutePlan():
        final request = await _builder.build(
          question: q,
          plan: route,
          today: dateOnly(_clock()),
        );
        return AiPrepared(request: request, plan: route);
    }
  }

  /// Sends [request]. Throws [AiFailure] for every failure, including AI
  /// being off, consent missing and provider errors.
  Future<AiSendResult> send(AiRequest request) async {
    final provider = await _authorise(await _readSettings());
    try {
      final reply = await provider.send(request);
      return AiSendResult(reply: reply, providerId: provider.id);
    } on AiFailure {
      rethrow;
    } on Object catch (e) {
      throw AiFailure(AiFailureKind.unknown, detail: e.runtimeType.toString());
    }
  }

  Future<AiProvider> _authorise(
    AiSettings settings, {
    bool checkConsent = true,
  }) async {
    if (!settings.enabled) throw const AiFailure(AiFailureKind.disabled);
    final provider = _registry.resolve(settings.providerId);
    if (provider == null) throw const AiFailure(AiFailureKind.notConfigured);
    if (checkConsent && provider.isExternal && !settings.hasExternalConsent) {
      throw const AiFailure(AiFailureKind.consentRequired);
    }
    return provider;
  }
}
