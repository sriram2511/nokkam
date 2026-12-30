/// Input checks for the Settings module. Each returns an error message, or
/// null when the value is acceptable.
abstract final class SettingsValidators {
  static const maxDisplayName = 50;

  /// Whole steps per day.
  static const maxStepsTarget = 100000;

  /// Minutes in a day.
  static const maxScreenTimeMinutes = 1440;

  /// A display name is optional. Blank means "not set". Control characters
  /// are rejected so the name cannot break layouts or exports.
  static String? displayName(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return null;
    if (t.length > maxDisplayName) {
      return 'Use $maxDisplayName characters or fewer';
    }
    if (RegExp(r'[\x00-\x1F\x7F]').hasMatch(t)) {
      return 'Remove special characters';
    }
    return null;
  }

  /// Digits only. Blank means "no target".
  static String? stepsTarget(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return null;
    final n = parseWhole(t);
    if (n == null || n < 1) return 'Enter whole steps, 1 or more';
    if (n > maxStepsTarget) return 'Use $maxStepsTarget steps or fewer';
    return null;
  }

  /// Blank means no target.
  static String? screenTimeMinutes(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return null;
    final n = parseWhole(t);
    if (n == null || n < 1) return 'Enter whole minutes, 1 or more';
    if (n > maxScreenTimeMinutes) {
      return 'Use $maxScreenTimeMinutes minutes or fewer';
    }
    return null;
  }

  /// Null when [raw] is not a plain whole number. "1,000" is rejected rather
  /// than read as 1.
  static int? parseWhole(String raw) {
    final t = raw.trim();
    return RegExp(r'^\d+$').hasMatch(t) ? int.tryParse(t) : null;
  }

  /// The trimmed name, or null when blank.
  static String? normaliseName(String raw) {
    final t = raw.trim();
    return t.isEmpty ? null : t;
  }
}
