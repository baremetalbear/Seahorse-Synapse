-- recall_fused.sql
-- Module: M11
-- Purpose: one ranked list from up to four searches
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- Parameters: write them as $1, $2 ... so the Rust service can load this file unchanged
-- (docs/04-api-contract.md, "SQL files"). Test in psql with PREPARE ... EXECUTE.

-- ============================================================
-- [M11] SECTION 1: search CTEs
-- NEED:   One CTE per search (semantic and keyword now; fuzzy name and graph in phase 2), each with a rank column. The time filter goes inside every CTE.
-- READ:   https://www.postgresql.org/docs/18/tutorial-window.html
--         docs/03-design.md: Recall
-- ASK:    Which window function gives the rank, and what happens on ties?
--         Why must the time filter sit inside each search and not after fusion?
-- DONE:   Each CTE runs alone.
-- ============================================================
-- Parameters:
--   $1 vector(768) query embedding
--   $2 text        query question text
--   $3 text[]      allowed kinds (e.g. ARRAY['learning', 'episode'])
--   $4 integer     RRF constant k (60 per Cormack et al. 2009 & docs/03-design.md)
--   $5 bigint      final result limit (default 10)
-- Caller transaction sets:
--   SELECT set_config('seahorse.domains', $domains, true);
--   SET LOCAL hnsw.iterative_scan = relaxed_order;
WITH semantic AS (
  SELECT
    r.row_id,
    row_number() OVER (ORDER BY r.embedding <=> $1::vector(768) ASC, r.row_id ASC) AS rnk
  FROM memory.record AS r
  WHERE upper_inf(r.valid_period)
    AND upper_inf(r.recorded_period)
    AND r.status = 'active'
    AND r.embedding IS NOT NULL
    AND r.kind = ANY ($3::text[])
  ORDER BY r.embedding <=> $1::vector(768) ASC, r.row_id ASC
  LIMIT 50
),
keyword AS (
  SELECT
    r.row_id,
    row_number() OVER (ORDER BY ts_rank_cd(r.tsv, q) DESC, r.row_id ASC) AS rnk
  FROM memory.record AS r
  CROSS JOIN websearch_to_tsquery('english', $2::text) AS q
  WHERE r.tsv @@ q
    AND upper_inf(r.valid_period)
    AND upper_inf(r.recorded_period)
    AND r.status = 'active'
    AND r.kind = ANY ($3::text[])
  ORDER BY ts_rank_cd(r.tsv, q) DESC, r.row_id ASC
  LIMIT 50
),
fused AS (
  SELECT
    hits.row_id,
    sum(1.0 / ($4::integer + hits.rnk))::double precision AS score,
    array_agg(hits.channel ORDER BY hits.channel)         AS found_by
  FROM (
    SELECT row_id, rnk, 'semantic'::text AS channel FROM semantic
    UNION ALL
    SELECT row_id, rnk, 'keyword'::text  AS channel FROM keyword
  ) AS hits
  GROUP BY hits.row_id
)
SELECT
  r.memory_id,
  r.kind,
  r.body,
  d.name AS domain,
  r.context_refs,
  f.score,
  f.found_by,
  -- Episodes have no evidence (NULL); learnings default to (0, 0) when unconfirmed.
  CASE WHEN r.kind = 'learning' THEN coalesce(ev.successes, 0) ELSE NULL END AS successes,
  CASE WHEN r.kind = 'learning' THEN coalesce(ev.failures, 0)  ELSE NULL END AS failures
FROM fused AS f
JOIN memory.record AS r ON r.row_id = f.row_id
JOIN memory.domain AS d ON d.domain_id = r.domain_id
LEFT JOIN memory.learning_evidence AS ev
  ON ev.learning_id = r.memory_id
 AND r.kind = 'learning'
ORDER BY f.score DESC, r.row_id ASC
LIMIT $5::bigint;

