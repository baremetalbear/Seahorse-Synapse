-- 0007_outcome_log.sql
-- Module: M12 (runs BEFORE retain/recall; move to db/migrations/ when you start M12)
-- Purpose: the append-only outcome log and the evidence view
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- ============================================================
-- [M12] SECTION 1: outcome table
-- NEED:   One row per confirmed success or failure of a learning: learning_id FK -> memory.item, episode_id FK -> memory.item, domain_id FK -> memory.domain, result CHECK ('success','failure'), confirmed_by, confirmed_at.
-- READ:   docs/03-design.md: Confirmation and Promotion
--         https://www.postgresql.org/docs/18/ddl-constraints.html
-- ASK:    Should one episode be able to confirm the same learning twice? If not, which constraint stops it? Record the decision in notes/decisions/.
-- DONE:   db/tests/t12_outcomes.sql case 1 passes.
-- ============================================================
CREATE TABLE IF NOT EXISTS memory.outcome (
  outcome_id   bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  learning_id  uuid        NOT NULL REFERENCES memory.item (memory_id),
  episode_id   uuid        NOT NULL REFERENCES memory.item (memory_id),
  domain_id    smallint    NOT NULL REFERENCES memory.domain (domain_id),
  result       text        NOT NULL CHECK (result IN ('success', 'failure')),
  confirmed_by text        NOT NULL,
  confirmed_at timestamptz NOT NULL DEFAULT now(),
  -- One run (episode) can confirm a given learning at most once (prevents double-counting).
  UNIQUE (learning_id, episode_id)
);

CREATE INDEX IF NOT EXISTS outcome_learning_id_idx
  ON memory.outcome (learning_id);

-- ============================================================
-- [M12] SECTION 2: append-only enforcement
-- NEED:   The API and worker roles may INSERT and SELECT outcomes, never UPDATE or DELETE. Optionally add a BEFORE UPDATE OR DELETE / TRUNCATE trigger for defense-in-depth.
-- READ:   https://www.postgresql.org/docs/18/ddl-priv.html
--         https://www.postgresql.org/docs/18/sql-grant.html
-- ASK:    Who can still change a row if you only revoke privileges vs adding a trigger?
-- DONE:   t12 case 2 passes: an UPDATE as the api role fails.
-- ============================================================
-- 1. Privilege layer: API and worker can only INSERT and SELECT (never UPDATE or DELETE).
REVOKE UPDATE, DELETE, TRUNCATE ON memory.outcome
  FROM seahorse_api, seahorse_worker, seahorse_reader;

GRANT SELECT, INSERT ON memory.outcome TO seahorse_api, seahorse_worker;
GRANT USAGE, SELECT ON SEQUENCE memory.outcome_outcome_id_seq
  TO seahorse_api, seahorse_worker;
GRANT SELECT ON memory.outcome TO seahorse_reader;

-- 2. Trigger layer (defense in depth): blocks UPDATE/DELETE even if a role has extra grants.
CREATE OR REPLACE FUNCTION memory.reject_outcome_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'memory.outcome is append-only: % is forbidden', TG_OP
    USING ERRCODE = 'insufficient_privilege';
END
$$;

DROP TRIGGER IF EXISTS outcome_append_only ON memory.outcome;
CREATE TRIGGER outcome_append_only
  BEFORE UPDATE OR DELETE ON memory.outcome
  FOR EACH ROW
  EXECUTE FUNCTION memory.reject_outcome_mutation();

-- ============================================================
-- [M12] SECTION 3: row-level security
-- NEED:   Enable + FORCE RLS and the same seahorse.domains policy as memory.record.
-- READ:   https://www.postgresql.org/docs/18/ddl-rowsecurity.html
-- ASK:    What stops a caller in domain 1 from recording an outcome for a domain 2 learning?
-- DONE:   t12 case 3 passes.
-- ============================================================
ALTER TABLE memory.outcome ENABLE ROW LEVEL SECURITY;
ALTER TABLE memory.outcome FORCE ROW LEVEL SECURITY;

CREATE POLICY outcome_by_domain ON memory.outcome
  TO seahorse_api, seahorse_worker, seahorse_reader
  USING (
    domain_id = ANY (
      string_to_array(nullif(current_setting('seahorse.domains', true), ''), ',')::smallint[]
    )
  )
  WITH CHECK (
    domain_id = ANY (
      string_to_array(nullif(current_setting('seahorse.domains', true), ''), ',')::smallint[]
    )
  );

-- ============================================================
-- [M12] SECTION 4: evidence view
-- NEED:   memory.learning_evidence WITH (security_invoker = true): successes, failures, last_confirmed per learning_id.
-- READ:   https://www.postgresql.org/docs/18/sql-createview.html (security_invoker)
--         https://www.postgresql.org/docs/18/sql-expressions.html#SYNTAX-AGGATES (FILTER)
-- ASK:    Without security_invoker, whose row-level security does a view apply?
--         The scoring rule is open question 13. Why keep raw counts in the view instead of a score?
-- DONE:   t12 case 4 passes.
-- ============================================================
CREATE OR REPLACE VIEW memory.learning_evidence
WITH (security_invoker = true) AS
SELECT
  learning_id,
  count(*) FILTER (WHERE result = 'success') AS successes,
  count(*) FILTER (WHERE result = 'failure') AS failures,
  max(confirmed_at)                          AS last_confirmed
FROM memory.outcome
GROUP BY learning_id;

GRANT SELECT ON memory.learning_evidence
  TO seahorse_api, seahorse_worker, seahorse_reader;
