CREATE TABLE IF NOT EXISTS snapshots (
  owner TEXT PRIMARY KEY, updated INTEGER NOT NULL, counters TEXT NOT NULL
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS freshness ON snapshots(updated);
CREATE TABLE IF NOT EXISTS analytics (
  owner TEXT PRIMARY KEY, updated INTEGER NOT NULL, counters TEXT NOT NULL
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS analytics_freshness ON analytics(updated);
CREATE TABLE IF NOT EXISTS training (
  owner TEXT PRIMARY KEY, updated INTEGER NOT NULL, counters TEXT NOT NULL
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS training_freshness ON training(updated);
