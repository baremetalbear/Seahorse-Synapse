-- t09_graph.sql
-- Module: M9
-- Purpose: graph and links agree
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- Each case is a DO block that RAISEs an exception when the check fails,
-- so psql with ON_ERROR_STOP stops and test.sh fails. Wrap setup in a
-- transaction you roll back, so tests leave no data behind.

-- ============================================================
-- [M9] SECTION 1: case 1: link integrity
-- NEED:   A link to a missing memory fails.
-- READ:   https://www.postgresql.org/docs/18/ddl-constraints.html
-- ASK:    Foreign key or trigger, given memory_id isn't unique?
-- DONE:   Passes.
-- ============================================================
BEGIN;
SET LOCAL search_path = ag_catalog, "$user", public;

-- Case 1: link integrity (missing memory_id FK fails, and cross-domain entity link fails).
DO $$
DECLARE
  e1 uuid;
  e2 uuid;
BEGIN
  INSERT INTO knowledge.entity (domain_id, entity_type, name)
  VALUES (1, 'system', 'Payments Engine') RETURNING entity_id INTO e1;
  INSERT INTO knowledge.entity (domain_id, entity_type, name)
  VALUES (2, 'system', 'Catalog Portal') RETURNING entity_id INTO e2;

  -- Link to non-existent memory_id MUST fail (FK -> memory.item).
  BEGIN
    INSERT INTO knowledge.link (domain_id, memory_id, src_entity_id, relation)
    VALUES (1, uuidv7(), e1, 'mentions');
    RAISE EXCEPTION 'Case 1 failed: link to missing memory_id was accepted!';
  EXCEPTION WHEN foreign_key_violation THEN
    NULL;
  END;

  -- Cross-domain link (Payments entity -> Catalog entity) MUST fail (composite FK).
  BEGIN
    INSERT INTO knowledge.link (domain_id, src_entity_id, dst_entity_id, relation)
    VALUES (1, e1, e2, 'depends_on');
    RAISE EXCEPTION 'Case 1 failed: cross-domain link was accepted!';
  EXCEPTION WHEN foreign_key_violation THEN
    NULL;
  END;
END
$$;

-- ============================================================
-- [M9] SECTION 2: case 2: two hops
-- NEED:   Cypher and recursive SQL return the same two-hop set.
-- READ:   https://age.apache.org/
-- ASK:    How do you compare two result sets in SQL?
-- DONE:   Passes.
-- ============================================================
-- Build a 2-hop chain in domain 1 (Payments):
--   Payments Billing API --uses--> Payments Change Process --documented_in--> Context Layer doc @123 <--grounded_in-- Memory
-- plus a separate domain 2 (Catalog) entity/memory to prove RLS isolation.
DO $$
DECLARE
  e_api      uuid;
  e_proc     uuid;
  e_doc      uuid;
  e_prov     uuid;
  m_claims   uuid;
  m_prov     uuid;
  sql_ids    uuid[];
  cypher_ids uuid[];
  p          ag_catalog.agtype;
BEGIN
  INSERT INTO knowledge.entity (domain_id, entity_type, name)
  VALUES (1, 'system', 'Payments Billing API') RETURNING entity_id INTO e_api;
  INSERT INTO knowledge.entity (domain_id, entity_type, name)
  VALUES (1, 'process', 'Payments Change Process') RETURNING entity_id INTO e_proc;
  INSERT INTO knowledge.entity (domain_id, entity_type, name, context_id)
  VALUES (1, 'doc', 'Context Layer doc @123', 'doc@123') RETURNING entity_id INTO e_doc;
  INSERT INTO knowledge.entity (domain_id, entity_type, name)
  VALUES (2, 'system', 'Catalog Billing API') RETURNING entity_id INTO e_prov;

  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'learning') RETURNING memory_id INTO m_claims;
  INSERT INTO memory.item (domain_id, kind) VALUES (2, 'learning') RETURNING memory_id INTO m_prov;

  INSERT INTO memory.record
    (memory_id, kind, domain_id, body, content_hash, context_refs, valid_period, embedding_model)
  VALUES
    (m_claims, 'learning', 1, 'Always get a 2nd approver for Context Layer doc @123 changes.',
     '\x0901'::bytea, ARRAY['doc@123'], tstzrange(now(), NULL), 'nomic-embed-text'),
    (m_prov,   'learning', 2, 'Catalog billing secret.',
     '\x0902'::bytea, ARRAY['doc@999'], tstzrange(now(), NULL), 'nomic-embed-text');

  -- 2 entity-to-entity hops + 1 memory-to-entity link in Payments; 1 memory link in Catalog.
  INSERT INTO knowledge.link (domain_id, src_entity_id, dst_entity_id, relation) VALUES
    (1, e_api,  e_proc, 'uses'),
    (1, e_proc, e_doc,  'documented_in');
  INSERT INTO knowledge.link (domain_id, memory_id, src_entity_id, relation) VALUES
    (1, m_claims, e_doc,  'grounded_in'),
    (2, m_prov,   e_prov, 'grounded_in');

  -- Build the AGE projection (and call twice to prove rebuildability!).
  PERFORM knowledge.rebuild_age_graph();
  PERFORM knowledge.rebuild_age_graph();

  -- Switch to seahorse_api in Payments ('0,1') so RLS is active.
  SET LOCAL ROLE seahorse_api;
  PERFORM set_config('seahorse.domains', '0,1', true);

  -- 2a: Pure-SQL WITH RECURSIVE 2-hop walk from e_api.
  WITH RECURSIVE walk (entity_id, depth) AS (
    SELECT e_api, 0
    UNION ALL
    SELECT l.dst_entity_id, w.depth + 1
    FROM walk AS w
    JOIN knowledge.link AS l
      ON l.src_entity_id = w.entity_id
     AND l.dst_entity_id IS NOT NULL
     AND upper_inf(l.valid_period) AND upper_inf(l.recorded_period)
    WHERE w.depth < 3
  ) CYCLE entity_id SET is_cycle USING path
  SELECT array_agg(DISTINCT r.memory_id ORDER BY r.memory_id) INTO sql_ids
  FROM walk AS w
  JOIN knowledge.link AS l
    ON l.src_entity_id = w.entity_id
   AND l.memory_id IS NOT NULL
   AND upper_inf(l.valid_period) AND upper_inf(l.recorded_period)
  JOIN memory.record AS r
    ON r.memory_id = l.memory_id
   AND upper_inf(r.valid_period) AND upper_inf(r.recorded_period)
  WHERE NOT w.is_cycle;

  -- 2b: Apache AGE openCypher 2-hop walk from e_api (joined back to memory.record for RLS).
  p := ag_catalog.agtype_in(jsonb_build_object('start_id', e_api::text)::text::cstring);
  SELECT array_agg(DISTINCT r.memory_id ORDER BY r.memory_id) INTO cypher_ids
  FROM ag_catalog.cypher('seahorse', $c$
    MATCH (start:Entity {entity_id: $start_id})-[:RELATES_TO*0..3]->(e:Entity)<-[:MENTIONS]-(m:Memory)
    RETURN m.memory_id
  $c$, p) AS g(memory_id ag_catalog.agtype)
  JOIN memory.record AS r
    ON r.memory_id = trim(both '"' FROM g.memory_id::text)::uuid
   AND upper_inf(r.valid_period) AND upper_inf(r.recorded_period);

  IF sql_ids IS DISTINCT FROM ARRAY[m_claims] THEN
    RAISE EXCEPTION 'Case 2a failed: WITH RECURSIVE expected %, got %', ARRAY[m_claims], sql_ids;
  END IF;
  IF cypher_ids IS DISTINCT FROM sql_ids THEN
    RAISE EXCEPTION 'Case 2b failed: Cypher (%) != WITH RECURSIVE (%)', cypher_ids, sql_ids;
  END IF;

  RESET ROLE;
END
$$;

-- ============================================================
-- [M9] SECTION 3: case 3: fuzzy
-- NEED:   A misspelled entity name finds the right entity.
-- READ:   https://www.postgresql.org/docs/18/pgtrgm.html
-- ASK:    What threshold did you use?
-- DONE:   Passes.
-- ============================================================
DO $$
DECLARE
  found_name text;
BEGIN
  INSERT INTO knowledge.entity (domain_id, entity_type, name)
  VALUES (1, 'system', 'Payments Processing'),
         (2, 'system', 'Catalog Processing');

  SET LOCAL ROLE seahorse_api;
  PERFORM set_config('seahorse.domains', '0,1', true);

  SELECT name INTO found_name
  FROM knowledge.entity
  WHERE name % 'Paymentz Procesing'
  ORDER BY similarity(name, 'Paymentz Procesing') DESC
  LIMIT 1;

  IF found_name IS DISTINCT FROM 'Payments Processing' THEN
    RAISE EXCEPTION 'Case 3 failed: fuzzy search returned %', found_name;
  END IF;

  -- Catalog entity (domain 2) must be hidden by RLS even when searching its exact name.
  IF EXISTS (SELECT 1 FROM knowledge.entity WHERE domain_id = 2) THEN
    RAISE EXCEPTION 'Case 3 failed: domain 1 caller saw domain 2 entity via RLS!';
  END IF;

  RESET ROLE;
END
$$;

ROLLBACK;

