import 'package:drift/drift.dart';

import '../../domain/models/ai.dart';
import '../../domain/repositories/repositories.dart';
import '../database/app_database.dart';

/// AI settings in the existing `app_settings` table, under new keys. AI is
/// off when no key exists.
class DriftAiSettingsRepository implements AiSettingsRepository {
  DriftAiSettingsRepository(this._db);
  final AppDatabase _db;

  static const _enabledKey = 'ai_enabled';
  static const _consentKey = 'ai_external_consent_version';
  static const _reviewKey = 'ai_review_before_send';
  static const _providerKey = 'ai_provider';

  static const _keys = [_enabledKey, _consentKey, _reviewKey, _providerKey];

  SimpleSelectStatement<$AppSettingsTable, AppSettingRow> get _query =>
      _db.select(_db.appSettings)..where((s) => s.settingKey.isIn(_keys));

  static AiSettings _parse(List<AppSettingRow> rows) {
    final map = {for (final r in rows) r.settingKey: r.settingValue};
    return AiSettings(
      enabled: map[_enabledKey] == '1',
      consentVersion: int.tryParse(map[_consentKey] ?? ''),
      // On unless explicitly switched off.
      reviewBeforeSend: map[_reviewKey] != '0',
      providerId: map[_providerKey],
    );
  }

  @override
  Stream<AiSettings> watch() => _query.watch().map(_parse);

  @override
  Future<AiSettings> read() async => _parse(await _query.get());

  Future<void> _put(String key, String value) => _db
      .into(_db.appSettings)
      .insertOnConflictUpdate(
        AppSettingsCompanion.insert(settingKey: key, settingValue: value),
      );

  Future<void> _remove(String key) => (_db.delete(
    _db.appSettings,
  )..where((s) => s.settingKey.equals(key))).go();

  @override
  Future<void> enable({int? externalConsentVersion}) =>
      _db.transaction(() async {
        if (externalConsentVersion != null) {
          await _put(_consentKey, '$externalConsentVersion');
        }
        await _put(_enabledKey, '1');
      });

  @override
  Future<void> grantExternalConsent(int version) =>
      _put(_consentKey, '$version');

  @override
  Future<void> disable() => _db.transaction(() async {
    await _put(_enabledKey, '0');
    await _remove(_consentKey);
  });

  @override
  Future<void> setReviewBeforeSend(bool value) =>
      _put(_reviewKey, value ? '1' : '0');

  @override
  Future<void> setProviderId(String? id) =>
      id == null ? _remove(_providerKey) : _put(_providerKey, id);
}

/// Conversations and messages in Drift. They never leave the device.
class DriftAiConversationRepository implements AiConversationRepository {
  DriftAiConversationRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  @override
  Stream<List<AiConversation>> watchConversations() {
    final q = _db.select(_db.aiConversations)
      ..orderBy([
        (c) => OrderingTerm.desc(c.updatedAt),
        (c) => OrderingTerm.desc(c.id),
      ]);
    return q.watch().map(
      (rows) => [
        for (final r in rows)
          AiConversation(
            id: r.id,
            title: r.title,
            createdAt: r.createdAt,
            updatedAt: r.updatedAt,
          ),
      ],
    );
  }

  @override
  Stream<List<AiChatMessage>> watchMessages(int conversationId) {
    final q = _db.select(_db.aiMessages)
      ..where((m) => m.conversationId.equals(conversationId))
      ..orderBy([
        (m) => OrderingTerm.asc(m.createdAt),
        (m) => OrderingTerm.asc(m.id),
      ]);
    return q.watch().map(
      (rows) => [
        for (final r in rows)
          AiChatMessage(
            id: r.id,
            conversationId: r.conversationId,
            role: AiRole.fromName(r.role),
            body: r.body,
            createdAt: r.createdAt,
            providerId: r.providerId,
            details: AiMessageDetails.decode(r.details),
            payload: r.payload,
          ),
      ],
    );
  }

  @override
  Future<int> createConversation(String title) {
    final now = _clock();
    return _db
        .into(_db.aiConversations)
        .insert(
          AiConversationsCompanion.insert(
            title: title,
            createdAt: now,
            updatedAt: now,
          ),
        );
  }

  @override
  Future<int> addMessage({
    required int conversationId,
    required AiRole role,
    required String body,
    String? providerId,
    AiMessageDetails? details,
    String? payload,
  }) => _db.transaction(() async {
    final now = _clock();
    final id = await _db
        .into(_db.aiMessages)
        .insert(
          AiMessagesCompanion.insert(
            conversationId: conversationId,
            role: role.name,
            body: body,
            createdAt: now,
            providerId: Value(providerId),
            details: Value(details?.encode()),
            payload: Value(payload),
          ),
        );
    await (_db.update(_db.aiConversations)
          ..where((c) => c.id.equals(conversationId)))
        .write(AiConversationsCompanion(updatedAt: Value(now)));
    return id;
  });

  @override
  Future<void> deleteConversation(int id) => _db.transaction(() async {
    // Explicit, so it does not depend on the foreign-key cascade alone.
    await (_db.delete(
      _db.aiMessages,
    )..where((m) => m.conversationId.equals(id))).go();
    await (_db.delete(_db.aiConversations)..where((c) => c.id.equals(id))).go();
  });
}
