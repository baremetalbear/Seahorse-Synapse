-- retain_run.sql
-- Module: M10
-- Purpose: save one confirmed run: episode, new learning or link, outcome and outbox event
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- Parameters: write them as $1, $2 ... so the Rust service can load this file unchanged
-- (docs/04-api-contract.md, "SQL files"). Test in psql with PREPARE ... EXECUTE.

-- ============================================================
-- [M10] SECTION 1: parameters
-- NEED:   List the inputs as $n parameters, with a comment naming each.
-- READ:   https://www.postgresql.org/docs/18/sql-prepare.html
-- ASK:    Which values come from the caller, and which from the database?
-- DONE:   You can run it with PREPARE and EXECUTE.
-- ============================================================
-- Parameters:
--   $1  smallint    domain_id
--   $2  text        learning body
--   $3  bytea       learning content_hash (SHA-256)
--   $4  vector(768) learning embedding
--   $5  text        source_ref (run_id, e.g. 'run:payments-001')
--   $6  text[]      context_refs (e.g. ARRAY['doc@123'])
--   $7  text        episode body
--   $8  bytea       episode content_hash (SHA-256)
--   $9  vector(768) episode embedding
--   $10 text        embedding_model (e.g. 'nomic-embed-text')
--   $11 text        outcome result ('success' or 'failure')
--   $12 text        confirmed_by (engineer identity)
--   $13 timestamptz happened_at (valid_period lower bound)

-- ============================================================
-- [M10] SECTION 2: duplicate check & SECTION 3: records, outcome and outbox
-- One atomic statement: reuses existing current learning/episode on duplicate hash
-- (appending $5 to source_refs), otherwise inserts item + record, then inserts
-- outcome (ON CONFLICT DO NOTHING) and exactly one outbox event for new runs.
-- ============================================================
WITH existing_learning AS (
  SELECT memory_id
  FROM memory.record
  WHERE domain_id = $1::smallint
    AND kind = 'learning'
    AND content_hash = $3::bytea
    AND upper_inf(valid_period)
    AND upper_inf(recorded_period)
),
new_learning_item AS (
  INSERT INTO memory.item (domain_id, kind)
  SELECT $1::smallint, 'learning'
  WHERE NOT EXISTS (SELECT 1 FROM existing_learning)
  RETURNING memory_id
),
ins_learning AS (
  INSERT INTO memory.record
    (memory_id, kind, domain_id, body, content_hash, source_refs, context_refs,
     valid_period, embedding, embedding_model)
  SELECT
    nl.memory_id, 'learning', $1::smallint, $2::text, $3::bytea,
    ARRAY[$5::text], $6::text[], tstzrange($13::timestamptz, NULL),
    $4::vector(768), $10::text
  FROM new_learning_item AS nl
  ON CONFLICT (domain_id, content_hash)
    WHERE kind = 'learning' AND upper_inf(valid_period) AND upper_inf(recorded_period)
  DO UPDATE SET
    source_refs = CASE
      WHEN $5::text = ANY (memory.record.source_refs) THEN memory.record.source_refs
      ELSE array_append(memory.record.source_refs, $5::text)
    END
  RETURNING memory_id
),
upd_learning AS (
  UPDATE memory.record
  SET source_refs = CASE
    WHEN $5::text = ANY (source_refs) THEN source_refs
    ELSE array_append(source_refs, $5::text)
  END
  WHERE memory_id IN (SELECT memory_id FROM existing_learning)
    AND upper_inf(valid_period)
    AND upper_inf(recorded_period)
  RETURNING memory_id
),
final_learning AS (
  SELECT memory_id FROM ins_learning
  UNION
  SELECT memory_id FROM upd_learning
),
-- Episodes identify by (domain_id, run_id = source_refs[1]), NOT content_hash,
-- so retries of run_id are idempotent while distinct runs with identical summaries
-- remain distinct episodes and distinct outcome evidence.
existing_episode AS (
  SELECT memory_id
  FROM memory.record
  WHERE domain_id = $1::smallint
    AND kind = 'episode'
    AND source_refs[1] = $5::text
    AND upper_inf(valid_period)
    AND upper_inf(recorded_period)
),
new_episode_item AS (
  INSERT INTO memory.item (domain_id, kind)
  SELECT $1::smallint, 'episode'
  WHERE NOT EXISTS (SELECT 1 FROM existing_episode)
  RETURNING memory_id
),
ins_episode AS (
  INSERT INTO memory.record
    (memory_id, kind, domain_id, body, content_hash, source_refs, context_refs,
     valid_period, embedding, embedding_model)
  SELECT
    ne.memory_id, 'episode', $1::smallint, $7::text, $8::bytea,
    ARRAY[$5::text], $6::text[], tstzrange($13::timestamptz, NULL),
    $9::vector(768), $10::text
  FROM new_episode_item AS ne
  ON CONFLICT (domain_id, (source_refs[1]))
    WHERE kind = 'episode'
      AND upper_inf(valid_period)
      AND upper_inf(recorded_period)
      AND array_length(source_refs, 1) >= 1
  DO NOTHING
  RETURNING memory_id
),
final_episode AS (
  SELECT memory_id FROM ins_episode
  UNION
  SELECT memory_id FROM existing_episode
),
ins_outcome AS (
  INSERT INTO memory.outcome (learning_id, episode_id, domain_id, result, confirmed_by)
  SELECT l.memory_id, e.memory_id, $1::smallint, $11::text, $12::text
  FROM final_learning AS l
  CROSS JOIN final_episode AS e
  ON CONFLICT (learning_id, episode_id) DO NOTHING
  RETURNING outcome_id
),
ins_outbox AS (
  INSERT INTO ops.outbox (aggregate_id, event_type, payload)
  SELECT
    l.memory_id,
    'memory.retained',
    jsonb_build_object(
      'learning_id', l.memory_id,
      'episode_id',  e.memory_id,
      'domain_id',   $1::smallint,
      'source_ref',  $5::text
    )
  FROM final_learning AS l
  CROSS JOIN final_episode AS e
  WHERE EXISTS (SELECT 1 FROM ins_outcome)
  RETURNING event_id
)
SELECT
  l.memory_id AS learning_id,
  e.memory_id AS episode_id,
  (SELECT outcome_id FROM ins_outcome) AS outcome_id,
  (SELECT event_id   FROM ins_outbox)  AS outbox_event_id
FROM final_learning AS l
CROSS JOIN final_episode AS e;

