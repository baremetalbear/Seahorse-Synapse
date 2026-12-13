-- t04_versions.sql
-- Module: M5
-- Purpose: versioning rules hold
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- Each case is a DO block that RAISEs an exception when the check fails,
-- so psql with ON_ERROR_STOP stops and test.sh fails. Wrap setup in a
-- transaction you roll back, so tests leave no data behind.

-- ============================================================
-- [M5] SECTION 1: case 1: insert a memory
-- NEED:   A first version inserts.
-- READ:   design doc
-- ASK:    Which ranges do you give it?
-- DONE:   Passes.
-- ============================================================
BEGIN;

-- Helper: insert a learning item + first version; verify it succeeds.
DO $$
DECLARE
  mid uuid;
BEGIN
  INSERT INTO memory.item (domain_id, kind)
  VALUES (1, 'learning')
  RETURNING memory_id INTO mid;

  INSERT INTO memory.record
    (memory_id, kind, domain_id, body, content_hash, valid_period, recorded_period, embedding_model)
  VALUES
    (mid, 'learning', 1, 'Case 1 lesson', '\x0101'::bytea,
     tstzrange('2026-01-01 00:00+00', NULL),
     tstzrange('2026-01-01 00:00+00', NULL),
     'nomic-embed-text');

  IF (SELECT count(*) FROM memory.record WHERE memory_id = mid) IS DISTINCT FROM 1 THEN
    RAISE EXCEPTION 'Case 1 failed: expected 1 row';
  END IF;
END
$$;

-- ============================================================
-- [M5] SECTION 2: case 2: overlap rejected
-- NEED:   A second version with overlapping valid and recorded time fails.
-- READ:   https://www.postgresql.org/docs/18/ddl-constraints.html
-- ASK:    How does a DO block expect an error?
-- DONE:   Passes.
-- ============================================================
DO $$
DECLARE
  mid uuid;
BEGIN
  INSERT INTO memory.item (domain_id, kind)
  VALUES (1, 'learning')
  RETURNING memory_id INTO mid;

  INSERT INTO memory.record
    (memory_id, kind, domain_id, body, content_hash, valid_period, recorded_period, embedding_model)
  VALUES
    (mid, 'learning', 1, 'Overlap v1', '\x0201'::bytea,
     tstzrange('2026-01-01 00:00+00', NULL),
     tstzrange('2026-01-01 00:00+00', NULL),
     'nomic-embed-text');

  BEGIN
    INSERT INTO memory.record
      (memory_id, kind, domain_id, body, content_hash, valid_period, recorded_period, embedding_model)
    VALUES
      (mid, 'learning', 1, 'Overlap v2 (bad)', '\x0202'::bytea,
       tstzrange('2026-06-01 00:00+00', NULL),
       tstzrange('2026-06-01 00:00+00', NULL),
       'nomic-embed-text');
    RAISE EXCEPTION 'Case 2 failed: overlapping version was accepted!';
  EXCEPTION WHEN exclusion_violation THEN
    -- Expected: GiST exclusion constraint rejected the overlap.
    NULL;
  END;
END
$$;

-- ============================================================
-- [M5] SECTION 3: case 3: duplicate rejected
-- NEED:   Same domain, kind and hash as a current row fails.
-- READ:   https://www.postgresql.org/docs/18/indexes-partial.html
-- ASK:    What about the same hash in another domain?
-- DONE:   Passes.
-- ============================================================
DO $$
DECLARE
  mid1 uuid;
  mid2 uuid;
  mid_other_domain uuid;
BEGIN
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'learning') RETURNING memory_id INTO mid1;
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'learning') RETURNING memory_id INTO mid2;
  INSERT INTO memory.item (domain_id, kind) VALUES (2, 'learning') RETURNING memory_id INTO mid_other_domain;

  INSERT INTO memory.record
    (memory_id, kind, domain_id, body, content_hash, valid_period, recorded_period, embedding_model)
  VALUES
    (mid1, 'learning', 1, 'Duplicate body', '\x0301'::bytea,
     tstzrange('2026-01-01 00:00+00', NULL),
     tstzrange('2026-01-01 00:00+00', NULL),
     'nomic-embed-text');

  -- Same domain + kind + content_hash as a current row MUST fail:
  BEGIN
    INSERT INTO memory.record
      (memory_id, kind, domain_id, body, content_hash, valid_period, recorded_period, embedding_model)
    VALUES
      (mid2, 'learning', 1, 'Duplicate body', '\x0301'::bytea,
       tstzrange('2026-02-01 00:00+00', NULL),
       tstzrange('2026-02-01 00:00+00', NULL),
       'nomic-embed-text');
    RAISE EXCEPTION 'Case 3 failed: duplicate current content_hash was accepted!';
  EXCEPTION WHEN unique_violation THEN
    NULL;
  END;

  -- Same hash in a DIFFERENT domain (domain 2) MUST succeed:
  INSERT INTO memory.record
    (memory_id, kind, domain_id, body, content_hash, valid_period, recorded_period, embedding_model)
  VALUES
    (mid_other_domain, 'learning', 2, 'Duplicate body', '\x0301'::bytea,
     tstzrange('2026-02-01 00:00+00', NULL),
     tstzrange('2026-02-01 00:00+00', NULL),
     'nomic-embed-text');
END
$$;

-- ============================================================
-- [M5] SECTION 4: case 4: change accepted
-- NEED:   Closing the current row then inserting a new version succeeds.
-- READ:   db/queries/change_memory.sql
-- ASK:    Why do [) bounds matter here?
-- DONE:   Passes.
-- ============================================================
DO $$
DECLARE
  mid uuid;
  change_ts timestamptz := '2026-10-20 12:00+00';
BEGIN
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'learning') RETURNING memory_id INTO mid;

  INSERT INTO memory.record
    (memory_id, kind, domain_id, body, content_hash, valid_period, recorded_period, embedding_model)
  VALUES
    (mid, 'learning', 1, 'Old rule', '\x0401'::bytea,
     tstzrange('2026-01-01 00:00+00', NULL),
     tstzrange('2026-01-01 00:00+00', NULL),
     'nomic-embed-text');

  -- Close the current row's recorded_period at change_ts: [2026-01-01, change_ts)
  UPDATE memory.record
  SET recorded_period = tstzrange(lower(recorded_period), change_ts)
  WHERE memory_id = mid AND upper_inf(recorded_period);

  -- Insert new version starting at change_ts: [change_ts, infinity) — touches cleanly, zero overlap!
  INSERT INTO memory.record
    (memory_id, kind, domain_id, body, content_hash, valid_period, recorded_period, embedding_model)
  VALUES
    (mid, 'learning', 1, 'New rule', '\x0402'::bytea,
     tstzrange('2026-01-01 00:00+00', NULL),
     tstzrange(change_ts, NULL),
     'nomic-embed-text');

  IF (SELECT count(*) FROM memory.record WHERE memory_id = mid) IS DISTINCT FROM 2 THEN
    RAISE EXCEPTION 'Case 4 failed: expected 2 versions';
  END IF;
END
$$;

-- ============================================================
-- [M5] SECTION 5: case 5: three time questions
-- NEED:   Rows A, B and C answer now, June 2026 and 15 October as the design doc shows.
-- READ:   design doc: Time and History
-- ASK:    Can you predict each answer before running?
-- DONE:   Passes.
-- ============================================================
DO $$
DECLARE
  mid uuid;
  ans_now text;
  ans_june text;
  ans_oct15 text;
BEGIN
  INSERT INTO memory.item (domain_id, kind) VALUES (1, 'learning') RETURNING memory_id INTO mid;

  -- Row A: On 1 Jan we recorded "follow doc @123" as valid forever. On 1 Nov we learned
  --        that doc @456 actually replaced it on 1 Oct, so we closed Row A's recorded_period at 1 Nov.
  INSERT INTO memory.record
    (memory_id, kind, domain_id, body, content_hash, context_refs, valid_period, recorded_period, embedding_model)
  VALUES
    (mid, 'learning', 1, 'Row A: follow doc @123', '\x0501'::bytea, ARRAY['doc@123'],
     tstzrange('2026-01-01 00:00+00', NULL),
     tstzrange('2026-01-01 00:00+00', '2026-11-01 00:00+00'),
     'nomic-embed-text');

  -- Row B: Recorded from 1 Nov onward — doc @123 was valid only from 1 Jan to 1 Oct.
  INSERT INTO memory.record
    (memory_id, kind, domain_id, body, content_hash, context_refs, valid_period, recorded_period, embedding_model)
  VALUES
    (mid, 'learning', 1, 'Row B: follow doc @123 (historical)', '\x0502'::bytea, ARRAY['doc@123'],
     tstzrange('2026-01-01 00:00+00', '2026-10-01 00:00+00'),
     tstzrange('2026-11-01 00:00+00', NULL),
     'nomic-embed-text');

  -- Row C: Recorded from 1 Nov onward — doc @456 is valid from 1 Oct onward.
  INSERT INTO memory.record
    (memory_id, kind, domain_id, body, content_hash, context_refs, valid_period, recorded_period, embedding_model)
  VALUES
    (mid, 'learning', 1, 'Row C: follow doc @456', '\x0503'::bytea, ARRAY['doc@456'],
     tstzrange('2026-10-01 00:00+00', NULL),
     tstzrange('2026-11-01 00:00+00', NULL),
     'nomic-embed-text');

  -- Q1: Which doc do we follow now? (valid now, recorded now) -> Row C
  SELECT body INTO ans_now FROM memory.record
  WHERE memory_id = mid AND valid_period @> now() AND recorded_period @> now();
  IF ans_now IS DISTINCT FROM 'Row C: follow doc @456' THEN
    RAISE EXCEPTION 'Case 5 Q1 failed: got %', ans_now;
  END IF;

  -- Q2: Which doc applied in June 2026 (as we know today)? -> Row B
  SELECT body INTO ans_june FROM memory.record
  WHERE memory_id = mid AND valid_period @> '2026-06-15 00:00+00'::timestamptz AND recorded_period @> now();
  IF ans_june IS DISTINCT FROM 'Row B: follow doc @123 (historical)' THEN
    RAISE EXCEPTION 'Case 5 Q2 failed: got %', ans_june;
  END IF;

  -- Q3: What did we believe on 15 October? (audit time-travel!) -> Row A
  SELECT body INTO ans_oct15 FROM memory.record
  WHERE memory_id = mid
    AND valid_period @> '2026-10-15 00:00+00'::timestamptz
    AND recorded_period @> '2026-10-15 00:00+00'::timestamptz;
  IF ans_oct15 IS DISTINCT FROM 'Row A: follow doc @123' THEN
    RAISE EXCEPTION 'Case 5 Q3 failed: got %', ans_oct15;
  END IF;
END
$$;

ROLLBACK;

