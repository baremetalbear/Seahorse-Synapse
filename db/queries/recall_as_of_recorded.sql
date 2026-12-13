-- recall_as_of_recorded.sql
-- Module: M5
-- Purpose: audit query — what was valid at $1 AND recorded at $2
-- Rule: write every section yourself. Ask the tutor for hints, not answers.
-- One statement per file so the Rust service loads it unchanged with include_str!.

-- ============================================================
-- [M5] SECTION 1: as known at
-- NEED:   Return rows where valid_period @> $1 AND recorded_period @> $2 (filtered by RLS).
-- READ:   docs/03-design.md: Time and History
-- ASK:    Why do you need both filters for audit questions?
-- DONE:   db/tests/t04_versions.sql case 5 returns row A for 15 October.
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
  AND r.recorded_period @> $2::timestamptz
ORDER BY r.row_id;
