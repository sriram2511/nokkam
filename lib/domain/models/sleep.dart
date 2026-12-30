/// A sleep stage a provider can report. [name] is the key stored in the
/// `sleep_sessions.stages` JSON, so do not rename values without a migration.
enum SleepStage {
  deep('Deep'),
  light('Light'),
  rem('REM'),
  awake('Awake'),
  asleep('Asleep'),
  inBed('In bed'),
  awakeInBed('Awake in bed'),
  outOfBed('Out of bed'),
  unknown('Unknown');

  const SleepStage(this.label);

  final String label;

  static SleepStage? fromName(String name) {
    for (final s in values) {
      if (s.name == name) return s;
    }
    return null;
  }

  /// Stages that count as time asleep. Awake, in-bed and unknown time do not.
  bool get isAsleep =>
      this == deep || this == light || this == rem || this == asleep;
}

/// One sleep session stored on this device. Times are local. [wakeDate] is the
/// local day the session ended, at midnight.
class SleepSession {
  const SleepSession({
    required this.id,
    required this.externalId,
    required this.startAt,
    required this.endAt,
    required this.wakeDate,
    required this.asleepMinutes,
    this.originApp,
    this.stageMinutes,
  });

  final int id;

  /// Record id in Health Connect, used to match a record on every sync.
  final String externalId;
  final DateTime startAt;
  final DateTime endAt;
  final DateTime wakeDate;

  /// Time asleep. Sum of the asleep stages when the provider gave stages,
  /// otherwise the whole session length (time in bed).
  final double asleepMinutes;

  /// Package name of the app that wrote the session. Null if unknown.
  final String? originApp;

  /// Minutes per stage. Null when the provider did not report stages.
  final Map<SleepStage, double>? stageMinutes;

  bool get hasStages => stageMinutes != null && stageMinutes!.isNotEmpty;

  /// Length from start to end, including awake time.
  Duration get inBed => endAt.difference(startAt);
}
