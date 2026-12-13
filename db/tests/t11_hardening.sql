-- t11_hardening.sql
-- Purpose: Permanent regression suite for Codex Phase 1 review findings (H1, H2, H4, H5).
-- Every assertion uses NULL-safe IS DISTINCT FROM, and the whole file runs in BEGIN ... ROLLBACK.

BEGIN;
SET LOCAL search_path = ag_catalog, "$user", public;

-- Case 1 (H1): Secondary copies (ops.outbox, ops.retain_gate_result, AGE backing tables) obey isolation.
DO $$
DECLARE
  ent1 uuid;
  ent2 uuid;
  cnt  bigint;
BEGIN
  INSERT INTO knowledge.entity (domain_id, entity_type, name) VALUES (1, 'system', 'Payments Core')   RETURNING entity_id INTO ent1;
  INSERT INTO knowledge.entity (domain_id, entity_type, name) VALUES (2, 'system', 'Catalog Core') RETURNING entity_id INTO ent2;
  PERFORM knowledge.rebuild_age_graph();

  SET LOCAL ROLE seahorse_api;
  PERFORM set_config('seahorse.domains', '0,1', true);

  -- API cannot SELECT ops.outbox
  BEGIN
    PERFORM count(*) FROM ops.outbox;
    RAISE EXCEPTION 'H1a failed: seahorse_api read ops.outbox!';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  -- API cannot SELECT ops.retain_gate_result
  BEGIN
    PERFORM count(*) FROM ops.retain_gate_result;
    RAISE EXCEPTION 'H1b failed: seahorse_api read ops.retain_gate_result!';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  -- Direct read of AGE backing table sees ONLY domain 1 (1 row, 0 domain-2 rows).
  SELECT count(*) INTO cnt FROM seahorse."Entity";
  IF cnt IS DISTINCT FROM 1 THEN
    RAISE EXCEPTION 'H1c failed: expected 1 visible AGE Entity in 0,1, got %', cnt;
  END IF;

  -- Unset seahorse.domains -> fail closed (0 AGE vertices).
  PERFORM set_config('seahorse.domains', '', true);
  SELECT count(*) INTO cnt FROM seahorse."Entity";
  IF cnt IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'H1d failed: unset seahorse.domains returned % AGE vertices', cnt;
  END IF;

  RESET ROLE;
END
$$;

-- Case 2 (H2): DB-level composite FKs enforce domain + kind on memory.outcome and knowledge.link.
DO $$
DECLARE
  l1 uuid; e1 uuid; l2 uuid; e2 uuid; ent1 uuid;
BEGIN
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'learning') RETURNING memory_id INTO l1;
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'episode')  RETURNING memory_id INTO e1;
  INSERT INTO memory.item (domain_id, kind) VALUES (2, 'learning') RETURNING memory_id INTO l2;
  INSERT INTO memory.item (domain_id, kind) VALUES (2, 'episode')  RETURNING memory_id INTO e2;
  INSERT INTO knowledge.entity (domain_id, entity_type, name) VALUES (1, 'system', 'Payments Hub') RETURNING entity_id INTO ent1;

  -- Wrong kind (episode passed as learning_id) MUST fail.
  BEGIN
    INSERT INTO memory.outcome (learning_id, episode_id, domain_id, result, confirmed_by)
    VALUES (e1, e1, 1, 'success', 'eng');
    RAISE EXCEPTION 'H2a failed: episode accepted as learning_id!';
  EXCEPTION WHEN foreign_key_violation THEN NULL;
  END;

  -- Cross-domain outcome (domain-1 learning + domain-2 episode) MUST fail.
  BEGIN
    INSERT INTO memory.outcome (learning_id, episode_id, domain_id, result, confirmed_by)
    VALUES (l1, e2, 1, 'success', 'eng');
    RAISE EXCEPTION 'H2b failed: cross-domain outcome accepted!';
  EXCEPTION WHEN foreign_key_violation THEN NULL;
  END;

  -- Cross-domain memory link (domain-1 link pointing at domain-2 memory) MUST fail.
  BEGIN
    INSERT INTO knowledge.link (domain_id, memory_id, src_entity_id, relation)
    VALUES (1, l2, ent1, 'mentions');
    RAISE EXCEPTION 'H2c failed: cross-domain memory link accepted!';
  EXCEPTION WHEN foreign_key_violation THEN NULL;
  END;
END
$$;

-- Case 3 (H4): Episode run identity allows distinct runs with identical summaries while blocking duplicate run_id.
DO $$
DECLARE
  ep1 uuid;
  ep2 uuid;
  ep3 uuid;
BEGIN
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'episode') RETURNING memory_id INTO ep1;
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'episode') RETURNING memory_id INTO ep2;
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'episode') RETURNING memory_id INTO ep3;

  -- Two DISTINCT runs with the EXACT SAME content_hash MUST both succeed.
  INSERT INTO memory.record
    (memory_id, kind, domain_id, body, content_hash, source_refs, valid_period, embedding_model)
  VALUES
    (ep1, 'episode', 1, 'Identical summary.', '\x4401'::bytea, ARRAY['run:h4-001'], tstzrange(now(), NULL), 'nomic-embed-text'),
    (ep2, 'episode', 1, 'Identical summary.', '\x4401'::bytea, ARRAY['run:h4-002'], tstzrange(now(), NULL), 'nomic-embed-text');

  -- Duplicate run_id ('run:h4-001') in the same domain MUST fail (record_current_episode_run).
  BEGIN
    INSERT INTO memory.record
      (memory_id, kind, domain_id, body, content_hash, source_refs, valid_period, embedding_model)
    VALUES
      (ep3, 'episode', 1, 'Retry summary.', '\x4402'::bytea, ARRAY['run:h4-001'], tstzrange(now(), NULL), 'nomic-embed-text');
    RAISE EXCEPTION 'H4 failed: duplicate episode run_id was accepted!';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;
END
$$;

-- Case 4 (H5): Global AGE rebuild is blocked for seahorse_worker; domain-scoped rebuild preserves other domains.
DO $$
DECLARE
  cnt bigint;
BEGIN
  INSERT INTO knowledge.entity (domain_id, entity_type, name) VALUES (1, 'system', 'Payments A'), (2, 'system', 'Catalog B');
  PERFORM knowledge.rebuild_age_graph();

  SET LOCAL ROLE seahorse_worker;
  PERFORM set_config('seahorse.domains', '0,1', true);

  BEGIN
    PERFORM knowledge.rebuild_age_graph();
    RAISE EXCEPTION 'H5a failed: seahorse_worker ran global rebuild_age_graph()!';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  PERFORM knowledge.rebuild_age_graph_for_domain(1::smallint);

  RESET ROLE;
  SELECT count(*) INTO cnt FROM seahorse."Entity" WHERE knowledge.age_domain_id(properties) = 2;
  IF cnt IS DISTINCT FROM 1 THEN
    RAISE EXCEPTION 'H5b failed: domain-1 rebuild wiped domain-2 AGE vertex (cnt=%)!', cnt;
  END IF;
END
$$;

ROLLBACK;
