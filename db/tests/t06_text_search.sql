-- t06_text_search.sql
-- Module: M6
-- Purpose: keyword search works
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- Each case is a DO block that RAISEs an exception when the check fails,
-- so psql with ON_ERROR_STOP stops and test.sh fails. Wrap setup in a
-- transaction you roll back, so tests leave no data behind.

-- ============================================================
-- [M6] SECTION 1: case 1: keyword
-- NEED:   "production change process" finds the change-process learning.
-- READ:   https://www.postgresql.org/docs/18/textsearch-controls.html
-- ASK:    Which words survive stemming?
-- DONE:   Passes.
-- ============================================================
BEGIN;

DO $$
DECLARE
  mid_match    uuid;
  mid_other    uuid;
  mid_provider uuid;
  top_id       uuid;
  hit_cnt      bigint;
BEGIN
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'learning') RETURNING memory_id INTO mid_match;
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'learning') RETURNING memory_id INTO mid_other;
  INSERT INTO memory.item (domain_id, kind) VALUES (2, 'learning') RETURNING memory_id INTO mid_provider;

  INSERT INTO memory.record
    (memory_id, kind, domain_id, body, content_hash, context_refs, valid_period, embedding_model)
  VALUES
    (mid_match, 'learning', 1,
     'For a production change in payments, follow the change process in Context Layer doc @123.',
     '\x0601'::bytea, ARRAY['doc@123'], tstzrange(now(), NULL), 'nomic-embed-text'),
    (mid_other, 'learning', 1,
     'Daily payments batch finishes at 04:00 UTC.',
     '\x0602'::bytea, ARRAY['doc@999'], tstzrange(now(), NULL), 'nomic-embed-text'),
    (mid_provider, 'learning', 2,
     'Catalog production change process uses Context Layer doc @777.',
     '\x0603'::bytea, ARRAY['doc@777'], tstzrange(now(), NULL), 'nomic-embed-text');

  -- Run keyword search as seahorse_api in payments ('0,1'): must find ONLY mid_match.
  SET LOCAL ROLE seahorse_api;
  PERFORM set_config('seahorse.domains', '0,1', true);

  SELECT count(*), min(r.memory_id::text)::uuid
    INTO hit_cnt, top_id
  FROM memory.record AS r
  CROSS JOIN websearch_to_tsquery('english', 'production change process') AS q
  WHERE r.tsv @@ q
    AND upper_inf(r.valid_period)
    AND upper_inf(r.recorded_period);

  IF hit_cnt IS DISTINCT FROM 1 OR top_id IS DISTINCT FROM mid_match THEN
    RAISE EXCEPTION 't06 failed: expected 1 hit (%), got % hits (top=%)', mid_match, hit_cnt, top_id;
  END IF;

  RESET ROLE;
END
$$;

ROLLBACK;

