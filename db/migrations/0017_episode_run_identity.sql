-- 0017_episode_run_identity.sql
-- Purpose: Close Codex review H4 — separate lesson deduplication from episode/run identity.
--   - Learnings (reusable lessons) deduplicate by (domain_id, content_hash) on current rows.
--   - Episodes (one run = one piece of evidence) deduplicate by (domain_id, source_refs[1])
--     so retries of the same run_id are idempotent, while two distinct runs with identical
--     summaries remain two distinct episodes and two distinct outcome rows.

DROP INDEX IF EXISTS memory.record_current_hash;

CREATE UNIQUE INDEX IF NOT EXISTS record_current_learning_hash
  ON memory.record (domain_id, content_hash)
  WHERE kind = 'learning'
    AND upper_inf(valid_period)
    AND upper_inf(recorded_period);

CREATE UNIQUE INDEX IF NOT EXISTS record_current_episode_run
  ON memory.record (domain_id, (source_refs[1]))
  WHERE kind = 'episode'
    AND upper_inf(valid_period)
    AND upper_inf(recorded_period)
    AND array_length(source_refs, 1) >= 1;

COMMENT ON INDEX memory.record_current_learning_hash IS 'Partial unique index on current learnings: deduplicates reusable lessons by (domain_id, content_hash).';
COMMENT ON INDEX memory.record_current_episode_run   IS 'Partial unique index on current episodes: enforces one episode per (domain_id, run_id) so retries are idempotent while distinct runs with identical summaries stay distinct evidence.';
