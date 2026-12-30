import '../../domain/repositories/repositories.dart';
import '../database/app_database.dart';

/// Stores app state as text in the existing `app_settings` table. Keys are
/// namespaced by feature, for example `health_connect.last_sync`.
class DriftKeyValueStore implements KeyValueStore {
  DriftKeyValueStore(this._db);
  final AppDatabase _db;

  @override
  Future<String?> read(String key) async {
    final row = await (_db.select(
      _db.appSettings,
    )..where((s) => s.settingKey.equals(key))).getSingleOrNull();
    return row?.settingValue;
  }

  @override
  Future<void> write(String key, String value) async {
    await _db
        .into(_db.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion.insert(settingKey: key, settingValue: value),
        );
  }

  @override
  Future<void> delete(String key) async {
    await (_db.delete(
      _db.appSettings,
    )..where((s) => s.settingKey.equals(key))).go();
  }
}
