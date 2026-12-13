-- 0005_agent_state.sql
-- Module: M5 (move to db/migrations/ when you start M5)
-- Purpose: short-lived agent session state on one timeline
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- ============================================================
-- [M5] SECTION 1: session state table
-- NEED:   Session state with a PostgreSQL 18 temporal primary key: PRIMARY KEY (session_id, valid_period WITHOUT OVERLAPS).
-- READ:   https://www.postgresql.org/docs/18/sql-createtable.html (WITHOUT OVERLAPS)
-- ASK:    Which extension makes a uuid column usable in this key?
--         Why is one time range enough here?
-- DONE:   Overlapping state for one session is rejected.
-- ============================================================
CREATE TABLE IF NOT EXISTS agent_state.session_state (
  session_id   uuid        NOT NULL,
  domain_id    smallint    NOT NULL REFERENCES memory.domain (domain_id),
  state        jsonb       NOT NULL DEFAULT '{}'::jsonb,
  valid_period tstzrange   NOT NULL,
  updated_at   timestamptz NOT NULL DEFAULT now(),
  -- PostgreSQL 18 temporal primary key (uses btree_gist under the hood):
  -- one session can never have two overlapping active states on this timeline.
  PRIMARY KEY (session_id, valid_period WITHOUT OVERLAPS)
);
