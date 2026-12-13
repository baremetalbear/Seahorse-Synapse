-- confirm_run.sql
-- Module: M12
-- Purpose: append one outcome row for a learning used in a run
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- Parameters: write them as $1, $2 ... so the Rust service can load this file unchanged
-- (docs/04-api-contract.md, "SQL files"). Test in psql with PREPARE ... EXECUTE.

-- ============================================================
-- [M12] SECTION 1: visibility check
-- NEED:   Fail unless both the learning and the episode are current and visible in the caller's domains.
-- READ:   https://www.postgresql.org/docs/18/ddl-rowsecurity.html
-- ASK:    Row-level security hides rows. How does the caller learn that an id was not found?
-- DONE:   Confirming an id from another domain affects no rows.
-- ============================================================
-- Parameters:
--   $1 uuid  learning_id
--   $2 uuid  episode_id
--   $3 text  result ('success' or 'failure')
--   $4 text  confirmed_by
-- Both learning and episode must be current and visible in the caller's RLS domains;
-- otherwise 0 rows are inserted and the API returns 404 (never leaking existence).
WITH visible AS (
  SELECT
    l.memory_id AS learning_id,
    e.memory_id AS episode_id,
    l.domain_id AS domain_id
  FROM memory.record AS l
  JOIN memory.record AS e
    ON e.memory_id = $2::uuid
   AND e.kind = 'episode'
   AND e.domain_id = l.domain_id
   AND upper_inf(e.valid_period)
   AND upper_inf(e.recorded_period)
  WHERE l.memory_id = $1::uuid
    AND l.kind = 'learning'
    AND upper_inf(l.valid_period)
    AND upper_inf(l.recorded_period)
),
ins_outcome AS (
  INSERT INTO memory.outcome (learning_id, episode_id, domain_id, result, confirmed_by)
  SELECT v.learning_id, v.episode_id, v.domain_id, $3::text, $4::text
  FROM visible AS v
  RETURNING outcome_id, learning_id, episode_id, domain_id, result, confirmed_by, confirmed_at
),
ins_outbox AS (
  INSERT INTO ops.outbox (aggregate_id, event_type, payload)
  SELECT
    o.learning_id,
    'outcome.recorded',
    jsonb_build_object(
      'outcome_id',   o.outcome_id,
      'learning_id',  o.learning_id,
      'episode_id',   o.episode_id,
      'domain_id',    o.domain_id,
      'result',       o.result,
      'confirmed_by', o.confirmed_by
    )
  FROM ins_outcome AS o
  RETURNING event_id
)
SELECT
  o.outcome_id,
  o.learning_id,
  o.episode_id,
  o.result,
  o.confirmed_by,
  o.confirmed_at,
  (SELECT event_id FROM ins_outbox) AS outbox_event_id
FROM ins_outcome AS o;

