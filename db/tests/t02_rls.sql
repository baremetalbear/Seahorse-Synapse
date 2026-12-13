-- t02_rls.sql
-- Module: M3
-- Purpose: domain isolation holds
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- Each case is a DO block that RAISEs an exception when the check fails,
-- so psql with ON_ERROR_STOP stops and test.sh fails. Wrap setup in a
-- transaction you roll back, so tests leave no data behind.

-- ============================================================
-- [M3] SECTION 1: case 1: forced
-- NEED:   Fail unless every memory table has row-level security enabled and forced.
-- READ:   https://www.postgresql.org/docs/18/catalog-pg-class.html
-- ASK:    Which pg_class columns tell you?
-- DONE:   Passes after 0005.
-- ============================================================
BEGIN;

-- Case 1: verify relrowsecurity AND relforcerowsecurity on memory.item, memory.record, agent_state.session_state.
DO $$
DECLARE
  tbl text;
  rls_on boolean;
  rls_forced boolean;
BEGIN
  FOREACH tbl IN ARRAY ARRAY['memory.item', 'memory.record', 'agent_state.session_state'] LOOP
    SELECT c.relrowsecurity, c.relforcerowsecurity
      INTO rls_on, rls_forced
    FROM pg_class AS c
    WHERE c.oid = tbl::regclass;

    IF NOT (rls_on AND rls_forced) THEN
      RAISE EXCEPTION 'Case 1 failed: % must have RLS enabled and forced (on=%, forced=%)',
        tbl, rls_on, rls_forced;
    END IF;
  END LOOP;
END
$$;

-- ============================================================
-- [M3] SECTION 2: case 2: no setting, no rows
-- NEED:   As the api role with no domain setting, a SELECT returns zero rows.
-- READ:   https://www.postgresql.org/docs/18/sql-set-role.html
-- ASK:    How do you switch role inside a test?
-- DONE:   Passes.
-- ============================================================
-- Seed 1 row in org (0), 1 row in payments (1), 1 row in catalog (2) as superuser, then test as seahorse_api.
DO $$
DECLARE
  mid0 uuid;
  mid1 uuid;
  mid2 uuid;
  cnt  bigint;
BEGIN
  INSERT INTO memory.item (domain_id, kind) VALUES (0, 'learning') RETURNING memory_id INTO mid0;
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'learning') RETURNING memory_id INTO mid1;
  INSERT INTO memory.item (domain_id, kind) VALUES (2, 'learning') RETURNING memory_id INTO mid2;

  INSERT INTO memory.record
    (memory_id, kind, domain_id, body, content_hash, valid_period, embedding_model)
  VALUES
    (mid0, 'learning', 0, 'Org-wide rule',  '\xaa00'::bytea, tstzrange(now(), NULL), 'nomic-embed-text'),
    (mid1, 'learning', 1, 'Payments secret',  '\xaa01'::bytea, tstzrange(now(), NULL), 'nomic-embed-text'),
    (mid2, 'learning', 2, 'Catalog secret','\xaa02'::bytea, tstzrange(now(), NULL), 'nomic-embed-text');

  -- Switch to non-superuser app role for this transaction.
  SET LOCAL ROLE seahorse_api;

  -- 2a: Unset seahorse.domains -> default-deny (0 rows).
  PERFORM set_config('seahorse.domains', '', true);
  SELECT count(*) INTO cnt FROM memory.record;
  IF cnt IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'Case 2a failed: unset seahorse.domains returned % rows (expected 0)', cnt;
  END IF;

  -- 2b: Payments caller ('0,1') sees org + payments (2 rows), 0 from catalog.
  PERFORM set_config('seahorse.domains', '0,1', true);
  SELECT count(*) INTO cnt FROM memory.record;
  IF cnt IS DISTINCT FROM 2 THEN
    RAISE EXCEPTION 'Case 2b failed: domains 0,1 returned % rows (expected 2)', cnt;
  END IF;
  IF EXISTS (SELECT 1 FROM memory.record WHERE domain_id = 2) THEN
    RAISE EXCEPTION 'Case 2b failed: payments caller saw catalog row!';
  END IF;

  -- 2c: Catalog caller ('0,2') sees org + catalog (2 rows), 0 from payments.
  PERFORM set_config('seahorse.domains', '0,2', true);
  SELECT count(*) INTO cnt FROM memory.record;
  IF cnt IS DISTINCT FROM 2 THEN
    RAISE EXCEPTION 'Case 2c failed: domains 0,2 returned % rows (expected 2)', cnt;
  END IF;
  IF EXISTS (SELECT 1 FROM memory.record WHERE domain_id = 1) THEN
    RAISE EXCEPTION 'Case 2c failed: catalog caller saw payments row!';
  END IF;

  RESET ROLE;
END
$$;

-- ============================================================
-- [M3] SECTION 3: case 3: no cross-domain write
-- NEED:   As the api role in domain 1, inserting a domain 2 row fails.
-- READ:   https://www.postgresql.org/docs/18/ddl-rowsecurity.html
-- ASK:    Which policy clause stops it?
-- DONE:   Passes.
-- ============================================================
DO $$
BEGIN
  -- 3a: seahorse_worker in payments ('0,1') cannot INSERT into catalog (domain 2) in memory.item.
  SET LOCAL ROLE seahorse_worker;
  PERFORM set_config('seahorse.domains', '0,1', true);
  BEGIN
    INSERT INTO memory.item (domain_id, kind) VALUES (2, 'learning');
    RAISE EXCEPTION 'Case 3a failed: worker in 0,1 inserted into domain 2!';
  EXCEPTION WHEN insufficient_privilege THEN
    -- Expected: RLS WITH CHECK blocked the cross-domain insert.
    NULL;
  END;

  -- 3b: seahorse_api in payments ('0,1') cannot INSERT into catalog (domain 2) in agent_state.session_state.
  RESET ROLE;
  SET LOCAL ROLE seahorse_api;
  PERFORM set_config('seahorse.domains', '0,1', true);
  BEGIN
    INSERT INTO agent_state.session_state (session_id, domain_id, state, valid_period)
    VALUES (uuidv7(), 2, '{"x":1}'::jsonb, tstzrange(now(), NULL));
    RAISE EXCEPTION 'Case 3b failed: api in 0,1 inserted into domain 2!';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;

  RESET ROLE;
END
$$;

ROLLBACK;

