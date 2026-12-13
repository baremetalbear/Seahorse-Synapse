-- 0011_age_graph.sql
-- Module: M9 (move to db/migrations/ when you start M9)
-- Purpose: the Apache AGE graph built from knowledge.link
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- ============================================================
-- [M9] SECTION 1: create the graph
-- NEED:   Create the AGE graph 'seahorse' and its vertex (Entity, Memory) and edge (MENTIONS, RELATES_TO, NEXT) labels. Grant usage on ag_catalog and the graph schema to app roles.
-- READ:   https://age.apache.org/
--         https://learn.microsoft.com/en-us/azure/postgresql/azure-ai/generative-ai-age-overview
-- ASK:    Where does AGE store a graph's data, and which schema does it create?
-- DONE:   SELECT * FROM ag_catalog.ag_graph shows 'seahorse'.
-- ============================================================
-- Apache AGE requires ag_catalog on search_path so internal types/opclasses (like graphid_ops) resolve.
SET LOCAL search_path = ag_catalog, "$user", public;

-- Create the Apache AGE graph 'seahorse' and its vertex/edge labels (idempotent).
-- Under the hood, AGE creates a regular PostgreSQL schema named 'seahorse' holding
-- one backing table per vertex label and one per edge label.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM ag_catalog.ag_graph WHERE name = 'seahorse') THEN
    PERFORM ag_catalog.create_graph('seahorse');
    PERFORM ag_catalog.create_vlabel('seahorse', 'Entity');
    PERFORM ag_catalog.create_vlabel('seahorse', 'Memory');
    PERFORM ag_catalog.create_elabel('seahorse', 'MENTIONS');
    PERFORM ag_catalog.create_elabel('seahorse', 'RELATES_TO');
    PERFORM ag_catalog.create_elabel('seahorse', 'NEXT');
  END IF;
END
$$;

-- Grant read/query access on ag_catalog and the 'seahorse' graph schema to app roles,
-- and write access on the graph backing tables to seahorse_worker.
GRANT USAGE ON SCHEMA ag_catalog, seahorse TO seahorse_api, seahorse_worker, seahorse_reader;
GRANT SELECT ON ALL TABLES IN SCHEMA seahorse TO seahorse_api, seahorse_reader;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA seahorse TO seahorse_worker;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA seahorse TO seahorse_api, seahorse_worker, seahorse_reader;

-- ============================================================
-- [M9] SECTION 2: rebuild routine
-- NEED:   A PL/pgSQL routine to rebuild the AGE graph from knowledge.link at any time.
-- READ:   https://www.postgresql.org/docs/18/plpgsql.html
-- ASK:    Why must the graph be rebuildable, and what triggers a rebuild?
-- DONE:   Dropping and rebuilding gives the same multi-hop results in t09_graph.sql.
-- ============================================================
CREATE OR REPLACE FUNCTION knowledge.rebuild_age_graph()
RETURNS void
LANGUAGE plpgsql
SET search_path = ag_catalog, "$user", public
AS $$
DECLARE
  rec record;
  p   ag_catalog.agtype;
BEGIN
  -- 1. Wipe existing AGE projection (relational knowledge.entity/link remains untouched).
  PERFORM * FROM ag_catalog.cypher('seahorse', $c$
    MATCH (n) DETACH DELETE n
  $c$) AS (v ag_catalog.agtype);

  -- 2. Project all entities into :Entity vertices.
  FOR rec IN
    SELECT entity_id::text AS entity_id, domain_id, entity_type, name
    FROM knowledge.entity
  LOOP
    p := ag_catalog.agtype_in(
      jsonb_build_object(
        'entity_id',   rec.entity_id,
        'domain_id',   rec.domain_id,
        'entity_type', rec.entity_type,
        'name',        rec.name
      )::text::cstring
    );
    PERFORM * FROM ag_catalog.cypher('seahorse', $c$
      CREATE (:Entity {
        entity_id:   $entity_id,
        domain_id:   $domain_id,
        entity_type: $entity_type,
        name:        $name
      })
    $c$, p) AS (v ag_catalog.agtype);
  END LOOP;

  -- 3. Project all memory.item rows referenced by current links into :Memory vertices.
  FOR rec IN
    SELECT DISTINCT i.memory_id::text AS memory_id, i.domain_id, i.kind
    FROM memory.item AS i
    JOIN knowledge.link AS l ON l.memory_id = i.memory_id
    WHERE upper_inf(l.valid_period) AND upper_inf(l.recorded_period)
  LOOP
    p := ag_catalog.agtype_in(
      jsonb_build_object(
        'memory_id', rec.memory_id,
        'domain_id', rec.domain_id,
        'kind',      rec.kind
      )::text::cstring
    );
    PERFORM * FROM ag_catalog.cypher('seahorse', $c$
      CREATE (:Memory {
        memory_id: $memory_id,
        domain_id: $domain_id,
        kind:      $kind
      })
    $c$, p) AS (v ag_catalog.agtype);
  END LOOP;

  -- 4. Project current entity-to-entity edges into :RELATES_TO.
  FOR rec IN
    SELECT src_entity_id::text AS src_id, dst_entity_id::text AS dst_id, domain_id, relation
    FROM knowledge.link
    WHERE dst_entity_id IS NOT NULL
      AND upper_inf(valid_period) AND upper_inf(recorded_period)
  LOOP
    p := ag_catalog.agtype_in(
      jsonb_build_object(
        'src_id',    rec.src_id,
        'dst_id',    rec.dst_id,
        'domain_id', rec.domain_id,
        'relation',  rec.relation
      )::text::cstring
    );
    PERFORM * FROM ag_catalog.cypher('seahorse', $c$
      MATCH (a:Entity {entity_id: $src_id}), (b:Entity {entity_id: $dst_id})
      CREATE (a)-[:RELATES_TO {domain_id: $domain_id, relation: $relation}]->(b)
    $c$, p) AS (e ag_catalog.agtype);
  END LOOP;

  -- 5. Project current memory-to-entity edges into :MENTIONS.
  FOR rec IN
    SELECT memory_id::text AS memory_id, src_entity_id::text AS entity_id, domain_id, relation
    FROM knowledge.link
    WHERE memory_id IS NOT NULL
      AND upper_inf(valid_period) AND upper_inf(recorded_period)
  LOOP
    p := ag_catalog.agtype_in(
      jsonb_build_object(
        'memory_id', rec.memory_id,
        'entity_id', rec.entity_id,
        'domain_id', rec.domain_id,
        'relation',  rec.relation
      )::text::cstring
    );
    PERFORM * FROM ag_catalog.cypher('seahorse', $c$
      MATCH (m:Memory {memory_id: $memory_id}), (e:Entity {entity_id: $entity_id})
      CREATE (m)-[:MENTIONS {domain_id: $domain_id, relation: $relation}]->(e)
    $c$, p) AS (e ag_catalog.agtype);
  END LOOP;
END
$$;

GRANT EXECUTE ON FUNCTION knowledge.rebuild_age_graph() TO seahorse_worker;

COMMENT ON FUNCTION knowledge.rebuild_age_graph() IS 'Rebuilds the Apache AGE seahorse graph projection cleanly from current relational rows in knowledge.entity, knowledge.link, and memory.item.';
