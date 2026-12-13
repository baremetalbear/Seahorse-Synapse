-- 0016_phase1_hardening.sql
-- Purpose: Close Phase 1 security & integrity findings from docs/codex_review.md (Batch 1: H1, H2, H5, M5, contract alignment).
--   1. H1: Restrict ops.outbox & ops.retain_gate_result privileges; Forced RLS on ops.retain_gate_result
--          and on all Apache AGE backing tables in schema 'seahorse'.
--   2. H2: Enforce matching domain_id AND kind on memory.outcome (via STORED generated kind columns + composite FKs)
--          and enforce matching domain_id on knowledge.link(memory_id, domain_id).
--   3. H5: Restrict global knowledge.rebuild_age_graph() to admin/maintenance only; add domain-scoped
--          knowledge.rebuild_age_graph_for_domain(p_domain_id smallint) for seahorse_worker.
--   4. M5: Extend pgAudit object-audit coverage (seahorse_auditor) to knowledge.entity, knowledge.link, ops.retain_job.
--   5. Contract alignment: align ops.retain_job.status with docs/04-api-contract.md ('queued','running','done','failed').

SET LOCAL search_path = ag_catalog, "$user", public;

-- ============================================================
-- 1. H1: Close secondary-copy isolation gaps (ops + AGE graph)
-- ============================================================
-- seahorse_api must NOT read or update ops.outbox (which carries full old/new memory bodies)
-- or ops.retain_gate_result. Keep INSERT on ops.outbox so confirm_run.sql can emit outcome.recorded events.
REVOKE SELECT, UPDATE, DELETE, TRUNCATE ON ops.outbox FROM seahorse_api, seahorse_reader;
GRANT INSERT ON ops.outbox TO seahorse_api;

REVOKE SELECT, INSERT, UPDATE, DELETE, TRUNCATE ON ops.retain_gate_result FROM seahorse_api;
ALTER TABLE ops.retain_gate_result ENABLE ROW LEVEL SECURITY;
ALTER TABLE ops.retain_gate_result FORCE ROW LEVEL SECURITY;

CREATE POLICY retain_gate_result_by_domain ON ops.retain_gate_result
  TO seahorse_worker, seahorse_reader
  USING (
    domain_id = ANY (
      string_to_array(nullif(current_setting('seahorse.domains', true), ''), ',')::smallint[]
    )
  )
  WITH CHECK (
    domain_id = ANY (
      string_to_array(nullif(current_setting('seahorse.domains', true), ''), ',')::smallint[]
    )
  );

-- Helper to extract integer domain_id from Apache AGE agtype properties map (returns NULL if absent -> fail closed).
CREATE OR REPLACE FUNCTION knowledge.age_domain_id(props ag_catalog.agtype)
RETURNS smallint
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT nullif(
    trim(both '"' FROM ag_catalog.agtype_access_operator(props, '"domain_id"'::ag_catalog.agtype)::text),
    'null'
  )::smallint;
$$;

GRANT EXECUTE ON FUNCTION knowledge.age_domain_id(ag_catalog.agtype)
  TO seahorse_api, seahorse_worker, seahorse_reader;

-- Enable + FORCE RLS on every Apache AGE vertex and edge backing table in schema 'seahorse'.
DO $$
DECLARE
  tbl text;
BEGIN
  FOREACH tbl IN ARRAY ARRAY[
    'seahorse."Entity"',
    'seahorse."Memory"',
    'seahorse."RELATES_TO"',
    'seahorse."MENTIONS"',
    'seahorse."NEXT"',
    'seahorse._ag_label_vertex',
    'seahorse._ag_label_edge'
  ] LOOP
    EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY', tbl);
    EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY', tbl);
    EXECUTE format('DROP POLICY IF EXISTS age_by_domain ON %s', tbl);
    EXECUTE format($pol$
      CREATE POLICY age_by_domain ON %s
        TO seahorse_api, seahorse_worker, seahorse_reader
        USING (
          knowledge.age_domain_id(properties) = ANY (
            string_to_array(nullif(current_setting('seahorse.domains', true), ''), ',')::smallint[]
          )
        )
        WITH CHECK (
          knowledge.age_domain_id(properties) = ANY (
            string_to_array(nullif(current_setting('seahorse.domains', true), ''), ',')::smallint[]
          )
        )
    $pol$, tbl);
  END LOOP;
END
$$;

-- ============================================================
-- 2. H2: Enforce domain + kind integrity on memory.outcome and knowledge.link
-- (Postgres FK checks bypass RLS, so composite FKs are required at the DB boundary.)
-- ============================================================
ALTER TABLE memory.item
  ADD CONSTRAINT item_memory_id_domain_id_key UNIQUE (memory_id, domain_id);

-- Add STORED constant-kind columns so existing INSERTs work unchanged while composite FKs
-- mathematically enforce: learning_id must be a 'learning' in outcome.domain_id, and
-- episode_id must be an 'episode' in outcome.domain_id.
ALTER TABLE memory.outcome
  ADD COLUMN IF NOT EXISTS learning_kind text GENERATED ALWAYS AS ('learning') STORED,
  ADD COLUMN IF NOT EXISTS episode_kind  text GENERATED ALWAYS AS ('episode')  STORED;

ALTER TABLE memory.outcome
  DROP CONSTRAINT IF EXISTS outcome_learning_id_fkey,
  DROP CONSTRAINT IF EXISTS outcome_episode_id_fkey,
  ADD CONSTRAINT outcome_learning_domain_kind_fkey
    FOREIGN KEY (learning_id, domain_id, learning_kind)
    REFERENCES memory.item (memory_id, domain_id, kind),
  ADD CONSTRAINT outcome_episode_domain_kind_fkey
    FOREIGN KEY (episode_id, domain_id, episode_kind)
    REFERENCES memory.item (memory_id, domain_id, kind);

-- Enforce same-domain memory_id on knowledge.link (MATCH SIMPLE allows NULL memory_id).
ALTER TABLE knowledge.link
  DROP CONSTRAINT IF EXISTS link_memory_id_fkey,
  ADD CONSTRAINT link_memory_domain_fkey
    FOREIGN KEY (memory_id, domain_id)
    REFERENCES memory.item (memory_id, domain_id);

-- ============================================================
-- 3. H5: Safe graph rebuild (global = admin-only; domain-scoped for worker)
-- ============================================================
REVOKE EXECUTE ON FUNCTION knowledge.rebuild_age_graph() FROM seahorse_worker, PUBLIC;

CREATE OR REPLACE FUNCTION knowledge.rebuild_age_graph_for_domain(p_domain_id smallint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ag_catalog, "$user", public
AS $$
DECLARE
  rec record;
  p   ag_catalog.agtype;
BEGIN
  -- 1. Delete ONLY vertices & edges belonging to p_domain_id (never touches other domains!).
  p := ag_catalog.agtype_in(jsonb_build_object('domain_id', p_domain_id)::text::cstring);
  PERFORM * FROM ag_catalog.cypher('seahorse', $c$
    MATCH (n {domain_id: $domain_id}) DETACH DELETE n
  $c$, p) AS (v ag_catalog.agtype);

  -- 2. Re-project entities for p_domain_id.
  FOR rec IN
    SELECT entity_id::text AS entity_id, domain_id, entity_type, name
    FROM knowledge.entity
    WHERE domain_id = p_domain_id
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

  -- 3. Re-project linked memory items for p_domain_id.
  FOR rec IN
    SELECT DISTINCT i.memory_id::text AS memory_id, i.domain_id, i.kind
    FROM memory.item AS i
    JOIN knowledge.link AS l ON l.memory_id = i.memory_id AND l.domain_id = i.domain_id
    WHERE i.domain_id = p_domain_id
      AND upper_inf(l.valid_period) AND upper_inf(l.recorded_period)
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

  -- 4. Re-project current entity-to-entity edges for p_domain_id.
  FOR rec IN
    SELECT src_entity_id::text AS src_id, dst_entity_id::text AS dst_id, domain_id, relation
    FROM knowledge.link
    WHERE domain_id = p_domain_id
      AND dst_entity_id IS NOT NULL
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
      MATCH (a:Entity {entity_id: $src_id, domain_id: $domain_id}),
            (b:Entity {entity_id: $dst_id, domain_id: $domain_id})
      CREATE (a)-[:RELATES_TO {domain_id: $domain_id, relation: $relation}]->(b)
    $c$, p) AS (e ag_catalog.agtype);
  END LOOP;

  -- 5. Re-project current memory-to-entity edges for p_domain_id.
  FOR rec IN
    SELECT memory_id::text AS memory_id, src_entity_id::text AS entity_id, domain_id, relation
    FROM knowledge.link
    WHERE domain_id = p_domain_id
      AND memory_id IS NOT NULL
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
      MATCH (m:Memory {memory_id: $memory_id, domain_id: $domain_id}),
            (e:Entity {entity_id: $entity_id, domain_id: $domain_id})
      CREATE (m)-[:MENTIONS {domain_id: $domain_id, relation: $relation}]->(e)
    $c$, p) AS (e ag_catalog.agtype);
  END LOOP;
END
$$;

GRANT EXECUTE ON FUNCTION knowledge.rebuild_age_graph_for_domain(smallint) TO seahorse_worker;

-- ============================================================
-- 4. M5 + API Contract alignment (pgAudit coverage & retain_job status)
-- ============================================================
GRANT INSERT, UPDATE, DELETE ON knowledge.entity, knowledge.link, ops.retain_job TO seahorse_auditor;

-- Align ops.retain_job.status with docs/04-api-contract.md ('queued','running','done','failed').
ALTER TABLE ops.retain_job
  DROP CONSTRAINT IF EXISTS retain_job_status_check,
  ADD CONSTRAINT retain_job_status_check
    CHECK (status IN ('queued', 'running', 'done', 'failed'));

-- Catalog comments for new constraints & functions
COMMENT ON FUNCTION knowledge.age_domain_id(ag_catalog.agtype) IS 'Extracts smallint domain_id from an Apache AGE vertex/edge agtype properties map for Forced RLS policies.';
COMMENT ON FUNCTION knowledge.rebuild_age_graph_for_domain(smallint) IS 'Domain-scoped AGE rebuild for seahorse_worker: deletes and rebuilds ONLY p_domain_id vertices/edges without touching other domains.';
COMMENT ON CONSTRAINT outcome_learning_domain_kind_fkey ON memory.outcome IS 'Enforces at DB boundary (independent of RLS) that learning_id references a real learning in the same domain_id.';
COMMENT ON CONSTRAINT outcome_episode_domain_kind_fkey  ON memory.outcome IS 'Enforces at DB boundary (independent of RLS) that episode_id references a real episode in the same domain_id.';
COMMENT ON CONSTRAINT link_memory_domain_fkey           ON knowledge.link IS 'Enforces at DB boundary (independent of RLS) that non-null memory_id belongs to the same domain_id as the link.';
COMMENT ON POLICY retain_gate_result_by_domain ON ops.retain_gate_result IS 'Forced RLS policy isolating quality-gate verdict rows to transaction-local seahorse.domains.';
