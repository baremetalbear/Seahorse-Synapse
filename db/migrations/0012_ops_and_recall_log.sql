-- 0012_ops_and_recall_log.sql
-- Module: M10 (move to db/migrations/ when you start M10)
-- Purpose: job queue, outbox, gate results (ops), lookup log (recall_log), and RLS on domain-scoped ops/log tables
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- ============================================================
-- [M10] SECTION 1: job queue (ops.retain_job)
-- NEED:   Retain jobs (job_id, domain_id, status, payload jsonb, result jsonb, error text, created_at, updated_at) that multiple workers can claim safely with FOR UPDATE SKIP LOCKED.
-- READ:   https://www.postgresql.org/docs/18/sql-select.html#SQL-FOR-UPDATE-SHARE
-- ASK:    What does SKIP LOCKED change for two workers?
-- DONE:   Two concurrent transactions claiming jobs never take the same row.
-- ============================================================
CREATE TABLE IF NOT EXISTS ops.retain_job (
  job_id     uuid        PRIMARY KEY DEFAULT uuidv7(),
  domain_id  smallint    NOT NULL REFERENCES memory.domain (domain_id),
  status     text        NOT NULL DEFAULT 'queued'
                         CHECK (status IN ('queued', 'running', 'succeeded', 'failed')),
  payload    jsonb       NOT NULL,
  result     jsonb,
  error      text,
  attempts   smallint    NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Partial index on queued jobs only: makes worker FOR UPDATE SKIP LOCKED polling O(queued).
CREATE INDEX IF NOT EXISTS retain_job_queued_idx
  ON ops.retain_job (created_at ASC)
  WHERE status = 'queued';

-- ============================================================
-- [M10] SECTION 2: outbox (ops.outbox)
-- NEED:   One event row per memory change, written in the same transaction.
-- READ:   search: transactional outbox pattern
-- ASK:    Which columns does a consumer need to process an event once?
-- DONE:   Every memory write has exactly one outbox row.
-- ============================================================
CREATE TABLE IF NOT EXISTS ops.outbox (
  event_id     bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  aggregate_id uuid        NOT NULL,
  event_type   text        NOT NULL,
  payload      jsonb       NOT NULL,
  created_at   timestamptz NOT NULL DEFAULT now(),
  published_at timestamptz
);

-- Partial index on unpublished events only: consumers scan only pending rows.
CREATE INDEX IF NOT EXISTS outbox_unpublished_idx
  ON ops.outbox (event_id ASC)
  WHERE published_at IS NULL;

-- ============================================================
-- [M10] SECTION 3: lookup log (recall_log.lookup)
-- NEED:   A log of searches, results and feedback, with domain_id and a query fingerprint (never raw question text unless governance approves).
-- READ:   docs/02-requirements.md: FR-13
-- ASK:    How do you fingerprint a question without storing it?
-- DONE:   A recall writes one lookup row.
-- ============================================================
CREATE TABLE IF NOT EXISTS recall_log.lookup (
  lookup_id         uuid        PRIMARY KEY DEFAULT uuidv7(),
  domain_id         smallint    NOT NULL REFERENCES memory.domain (domain_id),
  caller            text        NOT NULL,
  query_fingerprint bytea       NOT NULL,
  result_memory_ids uuid[]      NOT NULL DEFAULT '{}',
  channels          text[]      NOT NULL DEFAULT '{}',
  latency_ms        integer,
  feedback          text        CHECK (feedback IS NULL OR feedback IN ('helpful', 'unhelpful')),
  created_at        timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS lookup_domain_created_idx
  ON recall_log.lookup (domain_id, created_at DESC);

-- ============================================================
-- [M10] SECTION 4: retain gate results (ops.retain_gate_result)
-- NEED:   One row per gate verdict with candidate_hash, never candidate text.
-- READ:   docs/03-design.md: Retain, Quality gate (Logging)
-- ASK:    Why store the hash and not the rejected text?
-- DONE:   A rejected candidate leaves one verdict row and no memory row.
-- ============================================================
CREATE TABLE IF NOT EXISTS ops.retain_gate_result (
  gate_id         bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  candidate_hash  bytea       NOT NULL,
  domain_id       smallint    NOT NULL REFERENCES memory.domain (domain_id),
  kind            text        NOT NULL CHECK (kind IN ('learning', 'episode')),
  round           smallint    NOT NULL DEFAULT 1,
  stage           text        NOT NULL CHECK (stage IN ('deterministic', 'judge')),
  verdict         text        NOT NULL CHECK (verdict IN ('pass', 'rewrite', 'reject')),
  reasons         text[]      NOT NULL DEFAULT '{}',
  undefined_terms text[]      NOT NULL DEFAULT '{}',
  judge_model     text,
  prompt_version  text,
  memory_id       uuid        REFERENCES memory.item (memory_id),
  created_at      timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS retain_gate_result_domain_idx
  ON ops.retain_gate_result (domain_id, verdict, created_at DESC);

-- ============================================================
-- [M10] SECTION 5: row-level security on domain-scoped ops/log tables
-- NEED:   Enable + FORCE RLS and the seahorse.domains policy on ops.retain_job and recall_log.lookup so GET /v1/jobs/{id} and lookup reads cannot leak across domains.
-- READ:   https://www.postgresql.org/docs/18/ddl-rowsecurity.html
-- ASK:    Why must ops.retain_job have RLS if seahorse_api reads it? What about ops.outbox (worker-only)?
-- DONE:   Domain 2 session sees zero rows from domain 1 in ops.retain_job and recall_log.lookup.
-- ============================================================
ALTER TABLE ops.retain_job ENABLE ROW LEVEL SECURITY;
ALTER TABLE ops.retain_job FORCE ROW LEVEL SECURITY;

CREATE POLICY retain_job_by_domain ON ops.retain_job
  TO seahorse_api, seahorse_worker, seahorse_reader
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

ALTER TABLE recall_log.lookup ENABLE ROW LEVEL SECURITY;
ALTER TABLE recall_log.lookup FORCE ROW LEVEL SECURITY;

CREATE POLICY lookup_by_domain ON recall_log.lookup
  TO seahorse_api, seahorse_worker, seahorse_reader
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

-- ============================================================
-- Catalog comments (visible in \d+, Atlas, pgModeler, tbls)
-- ============================================================
COMMENT ON TABLE  ops.retain_job            IS 'Async retain job queue polled by seahorse-worker via FOR UPDATE SKIP LOCKED; Forced RLS isolates GET /v1/jobs/{job_id} by domain.';
COMMENT ON COLUMN ops.retain_job.job_id     IS 'PostgreSQL 18 UUIDv7 returned immediately by POST /v1/retain (HTTP 202 Accepted).';
COMMENT ON COLUMN ops.retain_job.domain_id  IS 'Owning business domain scoping Forced RLS (FK -> memory.domain).';
COMMENT ON COLUMN ops.retain_job.status     IS 'Job lifecycle: queued, running, succeeded, or failed.';
COMMENT ON COLUMN ops.retain_job.payload    IS 'JSONB retain request payload processed asynchronously by seahorse-worker.';
COMMENT ON COLUMN ops.retain_job.result     IS 'JSONB result summary (e.g., created memory_ids) populated on success.';
COMMENT ON COLUMN ops.retain_job.error      IS 'Failure reason or quality-gate rejection details populated when status = failed.';
COMMENT ON COLUMN ops.retain_job.attempts   IS 'Number of worker claim attempts for retry tracking.';
COMMENT ON INDEX  ops.retain_job_queued_idx IS 'Partial B-tree index on queued jobs only, keeping FOR UPDATE SKIP LOCKED claims fast.';
COMMENT ON POLICY retain_job_by_domain ON ops.retain_job IS 'Forced RLS policy preventing cross-domain reads/writes on GET /v1/jobs/{job_id}.';

COMMENT ON TABLE  ops.outbox              IS 'Transactional outbox (FR-12): every memory write inserts one event row in the exact same DB transaction so downstream consumers never miss or double-read events.';
COMMENT ON COLUMN ops.outbox.event_id     IS 'Monotonic sequential event ID used by consumers for ordering and idempotent deduplication.';
COMMENT ON COLUMN ops.outbox.aggregate_id IS 'Logical memory_id (or learning_id) this event describes.';
COMMENT ON COLUMN ops.outbox.event_type   IS 'Event name (e.g., memory.retained, memory.changed, outcome.recorded).';
COMMENT ON COLUMN ops.outbox.payload      IS 'JSONB event body for downstream subscribers.';
COMMENT ON COLUMN ops.outbox.published_at IS 'NULL until forwarded to downstream bus; indexed partially by outbox_unpublished_idx.';
COMMENT ON INDEX  ops.outbox_unpublished_idx IS 'Partial B-tree index covering only unpublished outbox events (published_at IS NULL).';

COMMENT ON TABLE  recall_log.lookup                   IS 'Privacy-safe recall audit log (FR-13): records query fingerprints and returned memory IDs without storing raw user question text. Forced RLS enabled.';
COMMENT ON COLUMN recall_log.lookup.lookup_id         IS 'PG18 UUIDv7 returned in POST /v1/recall responses so callers can attach feedback later.';
COMMENT ON COLUMN recall_log.lookup.query_fingerprint IS 'SHA-256 hash of normalized question text (never raw question text unless data governance approves).';
COMMENT ON COLUMN recall_log.lookup.result_memory_ids IS 'Ordered array of memory_ids returned to the agent.';
COMMENT ON COLUMN recall_log.lookup.channels          IS 'Which search channels ran (e.g., semantic, keyword, fuzzy_name, graph).';
COMMENT ON COLUMN recall_log.lookup.latency_ms        IS 'End-to-end recall latency in milliseconds for NFR-6 p50/p95 reporting.';
COMMENT ON COLUMN recall_log.lookup.feedback          IS 'Optional caller feedback: helpful or unhelpful.';
COMMENT ON POLICY lookup_by_domain ON recall_log.lookup IS 'Forced RLS policy isolating lookup audit logs to transaction-local seahorse.domains.';

COMMENT ON TABLE  ops.retain_gate_result                 IS 'Audit log of retain-time quality-gate verdicts (FR-15): stores candidate_hash only, never copies rejected text into a second table.';
COMMENT ON COLUMN ops.retain_gate_result.candidate_hash  IS 'SHA-256 hash of candidate text (debug rejections by replaying from source_ref).';
COMMENT ON COLUMN ops.retain_gate_result.stage           IS 'Gate stage: deterministic (rule checks) or judge (stateless LLM judge in Phase 3).';
COMMENT ON COLUMN ops.retain_gate_result.verdict         IS 'Gate decision: pass, rewrite, or reject.';
COMMENT ON COLUMN ops.retain_gate_result.reasons         IS 'Array of machine-readable rejection/rewrite reasons (used to improve extraction prompts).';
COMMENT ON COLUMN ops.retain_gate_result.undefined_terms IS 'Terms flagged by the stateless judge as undefined without source conversation context.';
COMMENT ON COLUMN ops.retain_gate_result.memory_id       IS 'FK -> memory.item(memory_id) populated only when the candidate passed and was written.';
