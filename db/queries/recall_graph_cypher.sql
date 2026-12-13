-- recall_graph_cypher.sql
-- Module: M9
-- Purpose: multi-hop memories (1..3 hops) from matched entities using Apache AGE Cypher
-- Rule: write every section yourself. Ask the tutor for hints, not answers.
-- One statement per file so the Rust service loads it unchanged with include_str!.

-- ============================================================
-- [M9] SECTION 1: Cypher multi-hop query
-- NEED:   Walk 1..3 hops in AGE graph 'seahorse' from matched entities using a bound agtype parameter, then join back to memory.record so RLS applies.
-- READ:   https://age.apache.org/
-- ASK:    How do you bound hop depth and pass parameters safely to cypher() without string interpolation?
-- DONE:   db/tests/t09_graph.sql case 2 returns the expected multi-hop memories.
-- ============================================================
-- Channel #4b (Apache AGE openCypher Multi-Hop Graph): walk 0..3 :RELATES_TO hops from
-- starting entity passed in bound agtype parameter $1 (e.g. '{"start_id":"<uuid>"}'::ag_catalog.agtype;
-- AGE requires the 3rd arg of cypher() to be a bare bind parameter — zero string interpolation!),
-- then join back to current memory.record rows so Forced RLS applies.
-- Caller transaction must have ag_catalog on search_path.
WITH cypher_hits AS (
  SELECT
    trim(both '"' FROM g.memory_id::text)::uuid AS memory_id,
    min((g.hops::text)::int)                    AS hops
  FROM ag_catalog.cypher(
    'seahorse',
    $c$
      MATCH p = (start:Entity {entity_id: $start_id})-[:RELATES_TO*0..3]->(e:Entity)<-[:MENTIONS]-(m:Memory)
      RETURN m.memory_id AS memory_id, length(p) - 1 AS hops
    $c$,
    $1
  ) AS g(memory_id ag_catalog.agtype, hops ag_catalog.agtype)
  GROUP BY trim(both '"' FROM g.memory_id::text)::uuid
)
SELECT
  r.row_id,
  r.memory_id,
  r.kind,
  d.name AS domain,
  r.body,
  r.context_refs,
  c.hops,
  row_number() OVER (ORDER BY c.hops ASC, r.row_id ASC) AS rnk
FROM cypher_hits AS c
JOIN memory.record AS r
  ON r.memory_id = c.memory_id
 AND upper_inf(r.valid_period)
 AND upper_inf(r.recorded_period)
 AND r.status = 'active'
JOIN memory.domain AS d ON d.domain_id = r.domain_id
ORDER BY c.hops ASC, r.row_id ASC
LIMIT $2::bigint;
