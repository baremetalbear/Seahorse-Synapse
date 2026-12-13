-- recall_as_of_valid.sql
-- Module: M5
-- Purpose: rows whose valid_period contains a given timestamp, as currently known
-- Rule: write every section yourself. Ask the tutor for hints, not answers.
-- One statement per file so the Rust service loads it unchanged with include_str!.

-- ============================================================
-- [M5] SECTION 1: as of valid time
-- NEED:   Return rows where valid_period @> $1 AND recorded_period @> now() (filtered by RLS).
-- READ:   https://www.postgresql.org/docs/18/rangetypes.html
-- ASK:    Which operator tests containment of a point in a range?
-- DONE:   db/tests/t04_versions.sql case 5 returns row B for June 2026.
-- ============================================================
SELECT
  r.row_id,
  r.memory_id,
  r.kind,
  d.name AS domain,
  r.status,
  r.body,
  r.context_refs,
  r.valid_period,
  r.recorded_period
FROM memory.record AS r
JOIN memory.domain AS d ON d.domain_id = r.domain_id
WHERE r.valid_period @> $1::timestamptz
  AND r.recorded_period @> now()
ORDER BY r.row_id;
