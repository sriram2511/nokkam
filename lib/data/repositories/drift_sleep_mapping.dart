import 'dart:convert';

import '../../domain/models/sleep.dart';
import '../database/app_database.dart';

/// Converts a stored sleep row to the domain model.
SleepSession sleepSessionFromRow(SleepSessionRow r) => SleepSession(
  id: r.id,
  externalId: r.externalId,
  startAt: r.startAt,
  endAt: r.endAt,
  wakeDate: dayFromKey(r.wakeDate),
  asleepMinutes: r.asleepMinutes,
  originApp: r.originApp,
  stageMinutes: decodeStages(r.stages),
);

/// Stage minutes as JSON, keyed by [SleepStage.name]. Null when there are no
/// stages to store.
String? encodeStages(Map<SleepStage, double>? stages) {
  if (stages == null || stages.isEmpty) return null;
  return jsonEncode({for (final e in stages.entries) e.key.name: e.value});
}

Map<SleepStage, double>? decodeStages(String? json) {
  if (json == null) return null;
  final raw = jsonDecode(json) as Map<String, dynamic>;
  final out = <SleepStage, double>{};
  for (final e in raw.entries) {
    final stage = SleepStage.fromName(e.key);
    final value = e.value;
    if (stage != null && value is num) out[stage] = value.toDouble();
  }
  return out.isEmpty ? null : out;
}

/// The local midnight of a `yyyy-MM-dd` key.
DateTime dayFromKey(String key) {
  final parts = key.split('-');
  return DateTime(
    int.parse(parts[0]),
    int.parse(parts[1]),
    int.parse(parts[2]),
  );
}
