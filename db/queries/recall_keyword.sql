-- recall_keyword.sql
-- Module: M6
-- Purpose: memories matching the question's words
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- Parameters: write them as $1, $2 ... so the Rust service can load this file unchanged
-- (docs/04-api-contract.md, "SQL files"). Test in psql with PREPARE ... EXECUTE.

-- ============================================================
-- [M6] SECTION 1: query
-- NEED:   Match with websearch_to_tsquery and rank with ts_rank_cd.
-- READ:   https://www.postgresql.org/docs/18/textsearch-controls.html
-- ASK:    What does ts_rank_cd use that ts_rank doesn't?
-- DONE:   "production change process" finds the change-process learning.
-- ============================================================
SELECT
  r.row_id,
  r.memory_id,
  r.kind,
  d.name AS domain,
  r.body,
  r.context_refs,
  ts_rank_cd(r.tsv, q) AS kw_score,
  row_number() OVER (ORDER BY ts_rank_cd(r.tsv, q) DESC, r.row_id ASC) AS rnk
FROM memory.record AS r
JOIN memory.domain AS d ON d.domain_id = r.domain_id
CROSS JOIN websearch_to_tsquery('english', $1::text) AS q
WHERE r.tsv @@ q
  AND upper_inf(r.valid_period)
  AND upper_inf(r.recorded_period)
  AND r.status = 'active'
ORDER BY kw_score DESC, r.row_id ASC
LIMIT $2::bigint;

