/// Creates the habits, habit_completions and priorities tables exactly as
/// schema 1 had them. Migration tests that start from an old schema call this,
/// because every real install has these tables from the first version. Run
/// each statement with `raw.execute`.
const legacyHabitTablesSql = <String>[
  '''
    CREATE TABLE habits (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL CHECK (length(name) BETWEEN 1 AND 80),
      description TEXT,
      created_at INTEGER NOT NULL DEFAULT (strftime('%s','now')),
      archived_at INTEGER
    )
  ''',
  '''
    CREATE TABLE habit_completions (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      habit_id INTEGER NOT NULL REFERENCES habits (id) ON DELETE CASCADE,
      date TEXT NOT NULL CHECK (length(date) BETWEEN 10 AND 10),
      completed_at INTEGER NOT NULL DEFAULT (strftime('%s','now')),
      UNIQUE (habit_id, date)
    )
  ''',
  '''
    CREATE TABLE priorities (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      title TEXT NOT NULL CHECK (length(title) BETWEEN 1 AND 120),
      category TEXT NOT NULL DEFAULT 'other',
      date TEXT NOT NULL CHECK (length(date) BETWEEN 10 AND 10),
      is_completed INTEGER NOT NULL DEFAULT 0,
      completed_at INTEGER,
      created_at INTEGER NOT NULL DEFAULT (strftime('%s','now'))
    )
  ''',
];
