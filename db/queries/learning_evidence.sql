-- learning_evidence.sql
-- Module: M12
-- Purpose: successes and failures for a list of learnings
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- Parameters: write them as $1, $2 ... so the Rust service can load this file unchanged
-- (docs/04-api-contract.md, "SQL files"). Test in psql with PREPARE ... EXECUTE.

-- ============================================================
-- [M12] SECTION 1: query
-- NEED:   Read the evidence view for an array of learning ids.
-- READ:   https://www.postgresql.org/docs/18/functions-array.html (ANY)
-- ASK:    How do you bind a list of uuids as one parameter?
-- DONE:   db/tests/t12_outcomes.sql counts match.
-- ============================================================
SELECT
  learning_id,
  successes,
  failures,
  last_confirmed
FROM memory.learning_evidence
WHERE learning_id = ANY ($1::uuid[]);

