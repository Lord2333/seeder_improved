CREATE TABLE IF NOT EXISTS stats (
  key TEXT PRIMARY KEY,
  count INTEGER NOT NULL DEFAULT 0
);

INSERT OR IGNORE INTO stats (key, count) VALUES ('cli_launches', 0);
