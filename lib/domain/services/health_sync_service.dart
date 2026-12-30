import '../models/health_integration.dart';
import '../repositories/repositories.dart';

/// Copies Health Connect records into the local database. It runs only when
/// the user asks for a sync. Nothing runs in the background.
///
/// How each kind is read:
///  * Daily totals (steps, distance, calories, sleep) are re-read for a window
///    of local days every sync. Health Connect has no per-day change feed, so
///    the window is recomputed from the provider.
///  * Record kinds (weight, body fat, workouts) use a changes token after the
///    first sync, so only additions and deletions since the last sync are read.
///    Without a usable token, they are read over the same window.
///
/// The window starts [windowDays] days before today. After a successful sync
/// it starts one day before the last successful sync, if that is later.
class HealthSyncService {
  HealthSyncService({
    required this.source,
    required this.imports,
    required this.store,
    required this.clock,
  });

  static const windowDays = 30;

  static const lastSyncKey = 'health_connect.last_sync';
  static const tokenKey = 'health_connect.changes_token';
  static const errorKey = 'health_connect.last_error';

  final HealthDataSource source;
  final HealthImportRepository imports;
  final KeyValueStore store;
  final DateTime Function() clock;

  Future<HealthSyncResult> sync() async {
    final granted = await source.grantedKinds();
    if (granted.isEmpty) {
      throw const HealthSyncException(
        'Allow at least one Health Connect data type first.',
      );
    }

    final now = clock();
    final today = _day(now);
    final lastSync = DateTime.tryParse(await store.read(lastSyncKey) ?? '');
    final from = _windowStart(today, lastSync);

    final records = {
      for (final k in granted)
        if (!k.isDailyTotal) k,
    };
    final daily = [
      for (final k in granted)
        if (k.isDailyTotal) k,
    ];
    final failed = <HealthDataKind>{};
    final messages = <String>[];
    var written = 0;
    var removed = 0;

    if (records.isNotEmpty) {
      final key = _kindsKey(records);
      final saved = _parseToken(await store.read(tokenKey));
      var windowRecords = <HealthDataKind>{};

      if (saved != null && saved.kinds == key) {
        try {
          final applied = await _applyChanges(saved.token);
          written += applied.written;
          removed += applied.removed;
          if (applied.token != null) {
            await store.write(tokenKey, '$key|${applied.token}');
          } else {
            windowRecords = records;
          }
        } catch (e) {
          // The saved token is still valid, so keep it for the next attempt.
          failed.addAll(records);
          messages.add(_describe(e));
        }
      } else {
        windowRecords = records;
      }

      if (windowRecords.isNotEmpty) {
        // Created before the window is read, so no change made in between is
        // missed by the next token.
        final token = await _tryCreateToken(records);
        for (final kind in windowRecords) {
          try {
            final data = await source.read(kind: kind, from: from, to: today);
            written += await imports.upsertImported(data);
            removed += await imports.reconcileImported(
              kind: kind,
              from: from,
              to: today,
              keep: data.externalIds,
            );
          } catch (e) {
            failed.add(kind);
            messages.add(_describe(e));
          }
        }
        if (token != null && windowRecords.every((k) => !failed.contains(k))) {
          await store.write(tokenKey, '$key|$token');
        } else {
          await store.delete(tokenKey);
        }
      }
    }

    for (final kind in daily) {
      try {
        final data = await source.read(kind: kind, from: from, to: today);
        written += await imports.upsertImported(data);
        removed += await imports.reconcileImported(
          kind: kind,
          from: from,
          to: today,
          keep: data.externalIds,
        );
      } catch (e) {
        failed.add(kind);
        messages.add(_describe(e));
      }
    }

    final failedKinds = granted.where(failed.contains).toList();
    if (failedKinds.isEmpty) {
      await store.write(lastSyncKey, now.toIso8601String());
      await store.delete(errorKey);
    } else {
      final names = failedKinds.map((k) => k.label).join(', ');
      final detail = messages.isEmpty ? '' : ' ${messages.first}';
      await store.write(errorKey, 'Could not read $names.$detail');
    }

    return HealthSyncResult(
      written: written,
      removed: removed,
      syncedAt: failedKinds.isEmpty ? now : null,
      failedKinds: failedKinds,
    );
  }

  /// Stops NOKKAM's read access and forgets the changes token. Imported rows
  /// stay on the device, marked with their source.
  Future<void> disconnect() async {
    await source.revokeAccess();
    await store.delete(tokenKey);
  }

  Future<_Applied> _applyChanges(String token) async {
    var written = 0;
    var removed = 0;
    var current = token;
    while (true) {
      final batch = await source.readChanges(current);
      if (batch.tokenExpired || batch.nextToken == null) {
        return _Applied(null, written, removed);
      }
      written += await imports.upsertImported(batch.upserted);
      removed += await imports.deleteImported(batch.deletedIds);
      current = batch.nextToken!;
      if (!batch.hasMore) return _Applied(current, written, removed);
    }
  }

  Future<String?> _tryCreateToken(Set<HealthDataKind> kinds) async {
    try {
      return await source.createChangesToken(kinds);
    } catch (_) {
      // Without a token the next sync reads the window again.
      return null;
    }
  }

  DateTime _windowStart(DateTime today, DateTime? lastSync) {
    final earliest = DateTime(
      today.year,
      today.month,
      today.day - (windowDays - 1),
    );
    if (lastSync == null) return earliest;
    final overlap = DateTime(lastSync.year, lastSync.month, lastSync.day - 1);
    return overlap.isAfter(earliest) ? overlap : earliest;
  }

  static DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

  static String _kindsKey(Set<HealthDataKind> kinds) =>
      (kinds.map((k) => k.name).toList()..sort()).join(',');

  static _SavedToken? _parseToken(String? raw) {
    if (raw == null) return null;
    final bar = raw.indexOf('|');
    if (bar <= 0 || bar == raw.length - 1) return null;
    final kinds = raw.substring(0, bar);
    return _SavedToken(kinds, raw.substring(bar + 1));
  }

  static String _describe(Object e) => e is HealthSyncException
      ? e.message
      : 'Health Connect returned an error.';
}

class _SavedToken {
  const _SavedToken(this.kinds, this.token);
  final String kinds;
  final String token;
}

class _Applied {
  const _Applied(this.token, this.written, this.removed);
  final String? token;
  final int written;
  final int removed;
}
