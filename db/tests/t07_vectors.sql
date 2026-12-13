-- t07_vectors.sql
-- Module: M7
-- Purpose: vector search behaves
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- Each case is a DO block that RAISEs an exception when the check fails,
-- so psql with ON_ERROR_STOP stops and test.sh fails. Wrap setup in a
-- transaction you roll back, so tests leave no data behind.

-- ============================================================
-- [M7] SECTION 1: case 1: wrong dimension rejected
-- NEED:   Inserting a vector of the wrong length fails.
-- READ:   https://github.com/pgvector/pgvector
-- ASK:    Where is the dimension enforced?
-- DONE:   Passes.
-- ============================================================
BEGIN;

-- Case 1: wrong vector dimension (3 instead of 768) must be rejected by pgvector.
DO $$
DECLARE
  mid uuid;
BEGIN
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'learning') RETURNING memory_id INTO mid;
  BEGIN
    INSERT INTO memory.record
      (memory_id, kind, domain_id, body, content_hash, valid_period, embedding, embedding_model)
    VALUES
      (mid, 'learning', 1, 'bad dim', '\x0701'::bytea, tstzrange(now(), NULL),
       '[1,2,3]'::vector, 'nomic-embed-text');
    RAISE EXCEPTION 'Case 1 failed: wrong-dimension vector was accepted!';
  EXCEPTION WHEN data_exception THEN
    NULL;
  END;
END
$$;

-- ============================================================
-- [M7] SECTION 2: case 2: index used
-- NEED:   The semantic query uses the HNSW index on current rows.
-- READ:   https://www.postgresql.org/docs/18/using-explain.html
-- ASK:    How do you assert on a plan inside a test, or should that be a Python test?
-- DONE:   Passes.
-- ============================================================
-- Case 2: verify cosine nearest-neighbour ranking + RLS isolation + EXPLAIN uses record_emb_hnsw.
DO $$
DECLARE
  v_near     vector(768);
  v_far      vector(768);
  mid_near   uuid;
  mid_far    uuid;
  mid_other  uuid;
  top_id     uuid;
  hit_cnt    bigint;
  plan_line  text;
  plan_text  text := '';
BEGIN
  -- Build two orthogonal 768-dim unit vectors:
  -- v_near = [1, 0, 0, ...], v_far = [0, 1, 0, ...]
  v_near := (ARRAY[1.0::real] || array_fill(0.0::real, ARRAY[767]))::vector(768);
  v_far  := (ARRAY[0.0::real, 1.0::real] || array_fill(0.0::real, ARRAY[766]))::vector(768);

  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'learning') RETURNING memory_id INTO mid_near;
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'learning') RETURNING memory_id INTO mid_far;
  INSERT INTO memory.item (domain_id, kind) VALUES (2, 'learning') RETURNING memory_id INTO mid_other;

  INSERT INTO memory.record
    (memory_id, kind, domain_id, body, content_hash, valid_period, embedding, embedding_model)
  VALUES
    (mid_near,  'learning', 1, 'Payments near vector',   '\x0702'::bytea, tstzrange(now(), NULL), v_near, 'nomic-embed-text'),
    (mid_far,   'learning', 1, 'Payments far vector',    '\x0703'::bytea, tstzrange(now(), NULL), v_far,  'nomic-embed-text'),
    (mid_other, 'learning', 2, 'Catalog near vector', '\x0704'::bytea, tstzrange(now(), NULL), v_near, 'nomic-embed-text');

  SET LOCAL ROLE seahorse_api;
  PERFORM set_config('seahorse.domains', '0,1', true);
  SET LOCAL hnsw.iterative_scan = relaxed_order;

  -- 2a: Ranking + RLS check: searching for v_near in payments ('0,1') returns mid_near first and 2 total rows (hides domain 2).
  SELECT count(*) INTO hit_cnt
  FROM memory.record AS r
  WHERE upper_inf(r.valid_period) AND upper_inf(r.recorded_period) AND r.embedding IS NOT NULL;
  IF hit_cnt IS DISTINCT FROM 2 THEN
    RAISE EXCEPTION 'Case 2a failed: expected 2 payments rows, got %', hit_cnt;
  END IF;

  SELECT r.memory_id INTO top_id
  FROM memory.record AS r
  WHERE upper_inf(r.valid_period) AND upper_inf(r.recorded_period) AND r.embedding IS NOT NULL
  ORDER BY r.embedding <=> v_near ASC
  LIMIT 1;
  IF top_id IS DISTINCT FROM mid_near THEN
    RAISE EXCEPTION 'Case 2a failed: expected nearest %, got %', mid_near, top_id;
  END IF;

  -- 2b: Plan check: prove Postgres uses our partial HNSW index record_emb_hnsw.
  SET LOCAL enable_seqscan = off;
  SET LOCAL enable_bitmapscan = off;
  FOR plan_line IN
    EXECUTE format(
      'EXPLAIN (COSTS OFF) SELECT row_id FROM memory.record '
      'WHERE upper_inf(valid_period) AND upper_inf(recorded_period) AND embedding IS NOT NULL '
      'ORDER BY embedding <=> %L::vector(768) LIMIT 5',
      v_near::text
    )
  LOOP
    plan_text := plan_text || plan_line || E'\n';
  END LOOP;

  IF position('record_emb_hnsw' IN plan_text) = 0 THEN
    RAISE EXCEPTION 'Case 2b failed: EXPLAIN did not use record_emb_hnsw:% %', E'\n', plan_text;
  END IF;

  RESET ROLE;
END
$$;

ROLLBACK;

