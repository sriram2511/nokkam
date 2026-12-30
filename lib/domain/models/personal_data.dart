/// A group of personal data that can be cleared on its own, or all at once.
/// Each module's rows are only deleted by its own scope.
enum DataScope {
  health(
    'Health',
    'Weight, body fat, steps, distance, active minutes, calories burned, '
        'sleep records and workouts. Your height is kept.',
  ),
  nutrition(
    'Nutrition',
    'Logged meals, your custom foods, imported food datasets and calorie and '
        'macro targets.',
  ),
  learning(
    'Learning',
    'Books in your library, reading sessions and reading goals. The book '
        'search and metadata caches are kept.',
  ),
  discipline(
    'Discipline',
    'Habits and their completions, priorities, routines, personal goals and '
        'milestones.',
  ),
  digitalWellbeing(
    'Digital Wellbeing',
    'Saved screen-time history, screen-time targets and alert settings.',
  ),
  aiAssistant(
    'AI Assistant',
    'AI conversations and their messages. AI settings and consent are kept.',
  ),
  everything(
    'Everything',
    'All data above, plus the book caches, and every setting: theme, height, '
        'profile name, units, steps target and the saved Google Books key. '
        'Settings return to their defaults.',
  );

  const DataScope(this.label, this.description);

  final String label;
  final String description;

  bool get isModule => this != everything;
}

/// A row count for one table or setting group, shown before a clear.
class DataCount {
  const DataCount(this.label, this.count);

  final String label;
  final int count;
}

/// Facts about the on-device database, for the Data page.
class DatabaseInfo {
  const DatabaseInfo({
    required this.fileName,
    required this.bytes,
    required this.schemaVersion,
  });

  final String fileName;

  /// Null when the file cannot be read.
  final int? bytes;
  final int schemaVersion;
}

/// Settings that are never exported, because they are credentials.
const secretSettingKeys = {'google_books_api_key'};
