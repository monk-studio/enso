-- One row per report. What a report looks like: Report in packages/enso/src/faults.ts
CREATE TABLE faults (
  id TEXT PRIMARY KEY,
  received INTEGER NOT NULL,
  at INTEGER NOT NULL,
  -- The same for reports that most likely have the same cause, across runs and versions
  same TEXT NOT NULL,
  origin TEXT NOT NULL,
  kind TEXT NOT NULL,
  name TEXT NOT NULL,
  message TEXT NOT NULL,
  control TEXT,
  control_id TEXT,
  property TEXT,
  -- JSON, innermost call first
  stack TEXT NOT NULL,
  -- How often it had happened in that run so far: 1, 10, 100 ...
  count INTEGER NOT NULL,
  run TEXT NOT NULL,
  app TEXT NOT NULL,
  version TEXT NOT NULL,
  build TEXT NOT NULL,
  script TEXT,
  binary TEXT,
  system TEXT NOT NULL,
  system_version TEXT NOT NULL,
  model TEXT
) STRICT;
CREATE INDEX faults_same ON faults (same, at);
CREATE INDEX faults_app ON faults (app, at);
CREATE INDEX faults_received ON faults (received);

-- One row per problem, for people to read. Beside MAX(at), SQLite takes the other columns from that same row: the latest report
CREATE VIEW problems AS
SELECT same, app, kind, name, message, control, control_id, property,
  MAX(at) AS last, COUNT(DISTINCT run) AS runs, GROUP_CONCAT(DISTINCT version) AS versions
FROM faults GROUP BY same;
