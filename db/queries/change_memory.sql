-- change_memory.sql
-- Module: M5
-- Purpose: replace the current version of a memory
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- Parameters: write them as $1, $2 ... so the Rust service can load this file unchanged
-- (docs/04-api-contract.md, "SQL files"). Test in psql with PREPARE ... EXECUTE.

-- ============================================================
-- [M5] SECTION 1: close the current row
-- NEED:   End the current row's recorded time. A closed range is what marks it replaced; there is no superseded status.
-- READ:   https://www.postgresql.org/docs/18/rangetypes.html
-- ASK:    Which bound do you set, and to what?
-- DONE:   The old row is no longer current.
-- ============================================================
-- Parameters:
--   $1 uuid        memory_id to replace
--   $2 text        new body
--   $3 bytea       new content_hash (SHA-256)
--   $4 text[]      new context_refs
--   $5 text[]      new source_refs
--   $6 tstzrange   new valid_period
--   $7 vector(768) new embedding
--   $8 text        embedding_model
-- Uses PostgreSQL 18 RETURNING OLD / NEW so the outbox captures before & after in one statement.
-- Preserves the unaffected earlier valid segment (Row B: [old_valid_from, new_valid_from))
-- whenever lower($6) > lower(old_valid_period), and supports successive changes cleanly by
-- targeting ONLY the current open-ended row (upper_inf(valid_period) AND upper_inf(recorded_period)).
WITH closed AS (
  UPDATE memory.record
  SET recorded_period = tstzrange(lower(recorded_period), now())
  WHERE memory_id = $1::uuid
    AND upper_inf(valid_period)
    AND upper_inf(recorded_period)
  RETURNING
    OLD.row_id          AS old_row_id,
    OLD.memory_id       AS memory_id,
    OLD.domain_id       AS domain_id,
    OLD.kind            AS kind,
    OLD.status          AS status,
    OLD.body            AS old_body,
    OLD.content_hash    AS old_content_hash,
    OLD.source_refs     AS old_source_refs,
    OLD.context_refs        AS old_context_refs,
    OLD.valid_period    AS old_valid_period,
    OLD.embedding       AS old_embedding,
    OLD.embedding_model AS old_embedding_model,
    NEW.recorded_period AS closed_recorded_period
),
preserved_b AS (
  INSERT INTO memory.record
    (memory_id, kind, domain_id, status, body, content_hash,
     source_refs, context_refs, valid_period, recorded_period, embedding, embedding_model)
  SELECT
    c.memory_id, c.kind, c.domain_id, c.status, c.old_body, c.old_content_hash,
    c.old_source_refs, c.old_context_refs,
    tstzrange(lower(c.old_valid_period), lower($6::tstzrange)),
    tstzrange(upper(c.closed_recorded_period), NULL),
    c.old_embedding, c.old_embedding_model
  FROM closed AS c
  WHERE lower($6::tstzrange) > lower(c.old_valid_period)
  RETURNING row_id, memory_id
),
inserted_c AS (
  INSERT INTO memory.record
    (memory_id, kind, domain_id, status, body, content_hash,
     source_refs, context_refs, valid_period, recorded_period, embedding, embedding_model)
  SELECT
    c.memory_id, c.kind, c.domain_id, c.status, $2::text, $3::bytea,
    $5::text[], $4::text[], $6::tstzrange,
    tstzrange(upper(c.closed_recorded_period), NULL),
    $7::vector(768), $8::text
  FROM closed AS c
  RETURNING row_id, memory_id, body, context_refs, valid_period, recorded_period
),
outbox AS (
  INSERT INTO ops.outbox (aggregate_id, event_type, payload)
  SELECT
    i.memory_id,
    'memory.changed',
    jsonb_build_object(
      'old_row_id',         c.old_row_id,
      'preserved_row_b_id', (SELECT row_id FROM preserved_b),
      'new_row_id',         i.row_id,
      'old_body',           c.old_body,
      'new_body',           i.body,
      'old_context_refs',       c.old_context_refs,
      'new_context_refs',       i.context_refs
    )
  FROM closed AS c
  JOIN inserted_c AS i ON i.memory_id = c.memory_id
  RETURNING event_id
)
SELECT
  i.row_id,
  i.memory_id,
  (SELECT row_id   FROM preserved_b) AS preserved_row_b_id,
  (SELECT event_id FROM outbox)      AS outbox_event_id
FROM inserted_c AS i;

