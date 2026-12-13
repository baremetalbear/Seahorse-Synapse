-- recall_semantic.sql
-- Module: M7
-- Purpose: nearest memories by meaning
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- Parameters: write them as $1, $2 ... so the Rust service can load this file unchanged
-- (docs/04-api-contract.md, "SQL files"). Test in psql with PREPARE ... EXECUTE.

-- ============================================================
-- [M7] SECTION 1: query
-- NEED:   Top n current memories by cosine distance in the session's domains.
-- READ:   https://github.com/pgvector/pgvector
-- ASK:    Which predicate lets the planner use your partial index?
-- DONE:   EXPLAIN shows the index.
-- ============================================================
-- Note on Section 2 (filtered search / Azure portability):
--   pgvector 1.0.0 (POC) defaults hnsw.iterative_scan to 'strict_order'.
--   Azure PG18 runs pgvector 0.8.7 where it defaults to 'off'.
--   The caller's transaction sets: SET LOCAL hnsw.iterative_scan = relaxed_order;
--   before executing this 1-statement query so domain filters never return fewer than $2 rows.
SELECT
  r.row_id,
  r.memory_id,
  r.kind,
  d.name AS domain,
  r.body,
  r.context_refs,
  (r.embedding <=> $1::vector(768)) AS cosine_distance,
  row_number() OVER (ORDER BY r.embedding <=> $1::vector(768) ASC, r.row_id ASC) AS rnk
FROM memory.record AS r
JOIN memory.domain AS d ON d.domain_id = r.domain_id
WHERE upper_inf(r.valid_period)
  AND upper_inf(r.recorded_period)
  AND r.status = 'active'
  AND r.embedding IS NOT NULL
ORDER BY r.embedding <=> $1::vector(768) ASC, r.row_id ASC
LIMIT $2::bigint;

-- ============================================================
-- [M7] SECTION 2: filtered search
-- NEED:   Keep enough results when a domain filter removes many.
-- READ:   pgvector README: iterative index scans
-- ASK:    strict_order or relaxed_order, and why?
-- DONE:   A filtered query still returns n rows.
-- ============================================================
-- Handled per transaction by caller (and tested in db/tests/t07_vectors.sql):
--   SET LOCAL hnsw.iterative_scan = relaxed_order;
-- Kept out of this file so recall_semantic.sql stays strictly 1 SQL statement for Rust include_str!.

