import '../models/ai.dart';

/// Id of the provider that calls the Gemini Developer API directly.
const geminiAiProviderId = 'gemini';

/// Id of the provider that sends requests to a backend.
const remoteAiProviderId = 'remote';

/// Id of the development-only provider. It exists in debug builds only.
const mockAiProviderId = 'mock';

/// Turns a request into a reply. The app talks to this interface only, so a
/// provider can be replaced without touching the chat or the context code.
///
/// A provider must not read any data of its own: everything it may use is in
/// the [AiRequest]. Streaming can be added later as a second method without
/// changing [send].
abstract interface class AiProvider {
  String get id;
  String get displayName;

  /// True when [send] leaves the device. External providers need consent.
  bool get isExternal;

  /// True when the provider can be used in this build (for example, a backend
  /// URL is configured).
  bool get isConfigured;

  /// Throws [AiFailure] when the request cannot be answered.
  Future<AiReply> send(AiRequest request);
}

/// Supplies a credential for the backend. Nothing is stored in the app build.
/// A future version can return a per-install token, a Firebase App Check
/// token or a Play Integrity token without changing the provider.
abstract interface class AuthTokenSource {
  /// The token to send as a bearer credential, or null for none.
  Future<String?> token();
}

/// No authentication. Fine for development only: a public backend without
/// abuse protection is not production-ready. See the README.
class NoAuthTokenSource implements AuthTokenSource {
  const NoAuthTokenSource();

  @override
  Future<String?> token() async => null;
}

/// The providers a build offers. The mock is added in debug builds only, by
/// the code that creates the registry.
class AiProviderRegistry {
  AiProviderRegistry(Iterable<AiProvider> providers)
    : _providers = {for (final p in providers) p.id: p};

  final Map<String, AiProvider> _providers;

  List<AiProvider> get all => _providers.values.toList();

  /// Providers that can be used right now.
  List<AiProvider> get usable => [
    for (final p in _providers.values)
      if (p.isConfigured) p,
  ];

  AiProvider? byId(String? id) => id == null ? null : _providers[id];

  /// The provider the user chose. When nothing was chosen, the first usable
  /// provider in registration order. A chosen provider that cannot be used
  /// gives null: the app never switches to another provider on its own.
  AiProvider? resolve(String? chosenId) {
    if (chosenId == null) {
      final u = usable;
      return u.isEmpty ? null : u.first;
    }
    final chosen = byId(chosenId);
    return chosen != null && chosen.isConfigured ? chosen : null;
  }
}
