-- recall_fuzzy.sql
-- Module: M9
-- Purpose: entities with a similar name, then their memories
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- Parameters: write them as $1, $2 ... so the Rust service can load this file unchanged
-- (docs/04-api-contract.md, "SQL files"). Test in psql with PREPARE ... EXECUTE.

-- ============================================================
-- [M9] SECTION 1: query
-- NEED:   Find entities by trigram similarity, then join to linked memories.
-- READ:   https://www.postgresql.org/docs/18/pgtrgm.html
-- ASK:    Which similarity threshold, and how do you change it per query?
-- DONE:   A misspelled name finds the entity.
-- ============================================================
-- Channel #3 (Fuzzy Name Search): match misspelled entity names via pg_trgm GIN
-- (entity_name_trgm_gin, default pg_trgm.similarity_threshold = 0.3; caller may adjust
-- via SET LOCAL pg_trgm.similarity_threshold = 0.25), then join to current linked memories.
WITH matched_entities AS (
  SELECT
    e.entity_id,
    similarity(e.name, $1::text) AS sim
  FROM knowledge.entity AS e
  WHERE e.name % $1::text
),
linked_memories AS (
  SELECT
    r.row_id,
    r.memory_id,
    r.kind,
    d.name AS domain,
    r.body,
    r.context_refs,
    max(me.sim) AS fuzzy_score
  FROM matched_entities AS me
  JOIN knowledge.link AS l
    ON l.src_entity_id = me.entity_id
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
  fuzzy_score,
  row_number() OVER (ORDER BY fuzzy_score DESC, row_id ASC) AS rnk
FROM linked_memories
ORDER BY fuzzy_score DESC, row_id ASC
LIMIT $2::bigint;

