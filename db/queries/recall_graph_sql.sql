-- recall_graph_sql.sql
-- Module: M9
-- Purpose: same multi-hop walk over knowledge.link using WITH RECURSIVE (comparison & fallback)
-- Rule: write every section yourself. Ask the tutor for hints, not answers.
-- One statement per file so the Rust service loads it unchanged with include_str!.

-- ============================================================
-- [M9] SECTION 1: recursive SQL multi-hop query
-- NEED:   Walk 1..3 hops over knowledge.link with WITH RECURSIVE and CYCLE detection, joining back to memory.record.
-- READ:   https://www.postgresql.org/docs/18/queries-with.html#QUERIES-WITH-RECURSIVE
-- ASK:    How does PostgreSQL's CYCLE clause prevent infinite loops?
-- DONE:   db/tests/t09_graph.sql case 2 matches recall_graph_cypher.sql.
-- ============================================================
-- Channel #4a (Pure-SQL Multi-Hop Graph Fallback): walk 0..3 hops from starting entity $1
-- over current knowledge.link edges with SQL-standard CYCLE detection to prevent loops,
-- then join back to current memory.record rows (Forced RLS applies automatically).
WITH RECURSIVE walk (entity_id, depth) AS (
  SELECT $1::uuid AS entity_id, 0 AS depth
  UNION ALL
  SELECT l.dst_entity_id, w.depth + 1
  FROM walk AS w
  JOIN knowledge.link AS l
    ON l.src_entity_id = w.entity_id
   AND l.dst_entity_id IS NOT NULL
   AND upper_inf(l.valid_period)
   AND upper_inf(l.recorded_period)
  WHERE w.depth < 3
) CYCLE entity_id SET is_cycle USING path,
reachable AS (
  SELECT entity_id, min(depth) AS hops
  FROM walk
  WHERE NOT is_cycle
  GROUP BY entity_id
),
hits AS (
  SELECT
    r.row_id,
    r.memory_id,
    r.kind,
    d.name AS domain,
    r.body,
    r.context_refs,
    min(re.hops) AS hops
  FROM reachable AS re
  JOIN knowledge.link AS l
    ON l.src_entity_id = re.entity_id
   AND l.memory_id IS NOT NULL
   AND upper_inf(l.valid_period)
   AND upper_inf(l.recorded_period)
  JOIN memory.record AS r
    ON r.memory_id = l.memory_id
   AND upper_inf(r.valid_period)
   AND upper_inf(r.recorded_period)
   AND r.status = 'active'
  JOIN memory.domain AS d ON d.domain_id = r.domain_id
  GROUP BY r.row_id, r.memory_id, r.kind, d.name, r.body, r.context_refs
)
SELECT
  row_id,
  memory_id,
  kind,
  domain,
  body,
  context_refs,
  hops,
  row_number() OVER (ORDER BY hops ASC, row_id ASC) AS rnk
FROM hits
ORDER BY hops ASC, row_id ASC
LIMIT $2::bigint;
