-- t12_outcomes.sql
-- Module: M12
-- Purpose: the outcome log is append-only and isolated
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- Each case is a DO block that RAISEs an exception when the check fails,
-- so psql with ON_ERROR_STOP stops and test.sh fails. Wrap setup in a
-- transaction you roll back, so tests leave no data behind.

-- ============================================================
-- [M12] SECTION 1: case 1: record an outcome
-- NEED:   A success for a visible learning and episode inserts one row.
-- READ:   docs/03-design.md: Confirmation and Promotion
-- ASK:    Which ids do you need first?
-- DONE:   Passes.
-- ============================================================
BEGIN;

-- Case 1: record an outcome as seahorse_api in domain 1 (and verify duplicate episode+learning fails).
DO $$
DECLARE
  lid uuid;
  eid uuid;
  cnt bigint;
BEGIN
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'learning') RETURNING memory_id INTO lid;
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'episode')  RETURNING memory_id INTO eid;

  SET LOCAL ROLE seahorse_api;
  PERFORM set_config('seahorse.domains', '0,1', true);

  INSERT INTO memory.outcome (learning_id, episode_id, domain_id, result, confirmed_by)
  VALUES (lid, eid, 1, 'success', 'engineer-a');

  SELECT count(*) INTO cnt FROM memory.outcome WHERE learning_id = lid;
  IF cnt IS DISTINCT FROM 1 THEN
    RAISE EXCEPTION 'Case 1 failed: expected 1 outcome row, got %', cnt;
  END IF;

  -- Duplicate confirmation for the same (learning_id, episode_id) must fail.
  BEGIN
    INSERT INTO memory.outcome (learning_id, episode_id, domain_id, result, confirmed_by)
    VALUES (lid, eid, 1, 'success', 'engineer-a');
    RAISE EXCEPTION 'Case 1 failed: duplicate (learning_id, episode_id) was accepted!';
  EXCEPTION WHEN unique_violation THEN
    NULL;
  END;

  RESET ROLE;
END
$$;

-- ============================================================
-- [M12] SECTION 2: case 2: no updates
-- NEED:   As the api role, UPDATE on memory.outcome fails.
-- READ:   https://www.postgresql.org/docs/18/ddl-priv.html
-- ASK:    Which error code do you expect?
-- DONE:   Passes.
-- ============================================================
DO $$
DECLARE
  lid uuid;
  eid uuid;
BEGIN
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'learning') RETURNING memory_id INTO lid;
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'episode')  RETURNING memory_id INTO eid;
  INSERT INTO memory.outcome (learning_id, episode_id, domain_id, result, confirmed_by)
  VALUES (lid, eid, 1, 'success', 'engineer-a');

  SET LOCAL ROLE seahorse_api;
  PERFORM set_config('seahorse.domains', '0,1', true);

  BEGIN
    UPDATE memory.outcome SET result = 'failure' WHERE learning_id = lid;
    RAISE EXCEPTION 'Case 2 failed: UPDATE on memory.outcome succeeded!';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;

  BEGIN
    DELETE FROM memory.outcome WHERE learning_id = lid;
    RAISE EXCEPTION 'Case 2 failed: DELETE on memory.outcome succeeded!';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;

  RESET ROLE;
END
$$;

-- ============================================================
-- [M12] SECTION 3: case 3: domain isolation
-- NEED:   With domain 2 set, no domain 1 outcomes are visible and none can be written.
-- READ:   https://www.postgresql.org/docs/18/ddl-rowsecurity.html
-- ASK:    Did you insert domain 1 outcomes first, as a role that can?
-- DONE:   Passes.
-- ============================================================
DO $$
DECLARE
  lid  uuid;
  eid1 uuid;
  eid2 uuid;
  cnt  bigint;
BEGIN
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'learning') RETURNING memory_id INTO lid;
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'episode')  RETURNING memory_id INTO eid1;
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'episode')  RETURNING memory_id INTO eid2;
  INSERT INTO memory.outcome (learning_id, episode_id, domain_id, result, confirmed_by)
  VALUES (lid, eid1, 1, 'success', 'engineer-a');

  -- Switch to domain 2 (catalog): must see 0 rows in memory.outcome AND in memory.learning_evidence!
  SET LOCAL ROLE seahorse_api;
  PERFORM set_config('seahorse.domains', '0,2', true);

  SELECT count(*) INTO cnt FROM memory.outcome WHERE learning_id = lid;
  IF cnt IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'Case 3 failed: domain 2 saw % domain-1 outcome rows', cnt;
  END IF;

  SELECT count(*) INTO cnt FROM memory.learning_evidence WHERE learning_id = lid;
  IF cnt IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'Case 3 failed: security_invoker view leaked % domain-1 rows to domain 2', cnt;
  END IF;

  -- Domain 2 cannot write an outcome into domain 1:
  BEGIN
    INSERT INTO memory.outcome (learning_id, episode_id, domain_id, result, confirmed_by)
    VALUES (lid, eid2, 1, 'failure', 'engineer-d');
    RAISE EXCEPTION 'Case 3 failed: domain 2 inserted outcome into domain 1!';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;

  RESET ROLE;
END
$$;

-- ============================================================
-- [M12] SECTION 4: case 4: evidence counts
-- NEED:   After two successes and one failure, the view shows 2 and 1.
-- READ:   https://www.postgresql.org/docs/18/sql-createview.html
-- ASK:    Does the view still respect row-level security?
-- DONE:   Passes.
-- ============================================================
DO $$
DECLARE
  lid  uuid;
  eid1 uuid;
  eid2 uuid;
  eid3 uuid;
  s_cnt bigint;
  f_cnt bigint;
BEGIN
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'learning') RETURNING memory_id INTO lid;
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'episode')  RETURNING memory_id INTO eid1;
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'episode')  RETURNING memory_id INTO eid2;
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'episode')  RETURNING memory_id INTO eid3;

  SET LOCAL ROLE seahorse_api;
  PERFORM set_config('seahorse.domains', '0,1', true);

  INSERT INTO memory.outcome (learning_id, episode_id, domain_id, result, confirmed_by) VALUES
    (lid, eid1, 1, 'success', 'engineer-a'),
    (lid, eid2, 1, 'success', 'engineer-b'),
    (lid, eid3, 1, 'failure', 'engineer-c');

  SELECT successes, failures INTO s_cnt, f_cnt
  FROM memory.learning_evidence
  WHERE learning_id = lid;

  IF s_cnt IS DISTINCT FROM 2 OR f_cnt IS DISTINCT FROM 1 THEN
    RAISE EXCEPTION 'Case 4 failed: expected (2, 1), got (%, %)', s_cnt, f_cnt;
  END IF;

  RESET ROLE;
END
$$;

ROLLBACK;

