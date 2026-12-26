PRAGMA foreign_keys=ON;
CREATE TABLE IF NOT EXISTS accounts(
  id TEXT PRIMARY KEY, nickname TEXT NOT NULL,
  login_hash TEXT NOT NULL UNIQUE, created INTEGER NOT NULL DEFAULT (unixepoch())
);
CREATE TABLE IF NOT EXISTS sessions(
  digest TEXT PRIMARY KEY, owner TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  expires INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS sessions_by_owner ON sessions(owner);
CREATE INDEX IF NOT EXISTS sessions_by_expiry ON sessions(expires);
CREATE TABLE IF NOT EXISTS sync_records(
  owner TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  id TEXT NOT NULL, kind TEXT NOT NULL, played INTEGER NOT NULL,
  label TEXT NOT NULL, detail TEXT NOT NULL, digest TEXT NOT NULL,
  updated INTEGER NOT NULL, payload TEXT NOT NULL, PRIMARY KEY(owner,id)
);
