/// Creates health_metrics and workouts exactly as schema 2 had them. Every
/// install from schema 2 on has these tables, so migration tests that start
/// from a later schema call this. Run each statement with `raw.execute`.
const legacyHealthTablesSql = <String>[
  '''
    CREATE TABLE health_metrics (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      type TEXT NOT NULL,
      value REAL NOT NULL,
      unit TEXT NOT NULL,
      measured_at INTEGER NOT NULL,
      source TEXT NOT NULL DEFAULT 'manual',
      external_id TEXT,
      created_at INTEGER NOT NULL DEFAULT (strftime('%s','now'))
    )
  ''',
  '''
    CREATE TABLE workouts (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      type TEXT NOT NULL,
      custom_label TEXT,
      duration_minutes INTEGER NOT NULL,
      started_at INTEGER NOT NULL,
      notes TEXT,
      source TEXT NOT NULL DEFAULT 'manual',
      external_id TEXT,
      created_at INTEGER NOT NULL DEFAULT (strftime('%s','now'))
    )
  ''',
];
