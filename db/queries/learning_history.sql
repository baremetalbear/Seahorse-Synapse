-- learning_history.sql
-- Module: M5 / API Phase 5
-- Purpose: every version of one learning ($1 = memory_id), oldest first
-- Rule: write every section yourself. Ask the tutor for hints, not answers.
-- One statement per file so the Rust service loads it unchanged with include_str!.

-- ============================================================
-- [M5] SECTION 1: version history
-- NEED:   Return all rows for memory_id = $1 (kind = 'learning'), ordered oldest first, with lower/upper bounds of valid_period and recorded_period.
-- READ:   docs/04-api-contract.md: GET /v1/learnings/{memory_id}/history
-- ASK:    How do you represent an infinite upper bound (upper_inf) so Rust maps it to JSON null?
-- DONE:   Returns rows A, B and C in order for the design's example.
-- ============================================================
SELECT
  r.row_id,
  r.memory_id,
  d.name AS domain,
  r.status,
  r.body,
  r.context_refs,
  r.source_refs,
  lower(r.valid_period) AS valid_from,
  CASE WHEN upper_inf(r.valid_period) THEN NULL ELSE upper(r.valid_period) END AS valid_to,
  lower(r.recorded_period) AS recorded_from,
  CASE WHEN upper_inf(r.recorded_period) THEN NULL ELSE upper(r.recorded_period) END AS recorded_to
FROM memory.record AS r
JOIN memory.domain AS d ON d.domain_id = r.domain_id
WHERE r.memory_id = $1::uuid
  AND r.kind = 'learning'
ORDER BY lower(r.recorded_period) ASC, r.row_id ASC;
