-- 0015_catalog_comments.sql
-- Purpose: attach human-readable catalog comments (pg_description) to every schema,
--          role, table, column, view, index, constraint, trigger, and RLS policy
--          created in migrations 0001-0009.
-- Why a separate forward migration? Never edit already-applied migrations (0001-0009);
-- Postgres stores COMMENT ON text inside pg_description so \d+, Atlas, pgModeler,
-- and tbls automatically display these definitions.
-- Note: stays in db/migrations_todo/ until 0010-0014 are applied (migrations 0010+
-- carry their own inline COMMENT ON statements).

-- ============================================================
-- Schemas (0002)
-- ============================================================
COMMENT ON SCHEMA memory      IS 'Core episodic memory store: domains, logical items, bitemporal records, and append-only outcomes.';
COMMENT ON SCHEMA knowledge   IS 'Relational source of truth for extracted entities and typed memory/entity links (projected into Apache AGE).';
COMMENT ON SCHEMA agent_state IS 'Short-lived per-session agent working scratchpad, isolated from durable learnings.';
COMMENT ON SCHEMA recall_log  IS 'Recall lookup audit trail storing query fingerprints and returned memory IDs (never raw question text without approval).';
COMMENT ON SCHEMA ops         IS 'Operational plumbing: retain jobs, transactional outbox, quality-gate verdicts, and recall evaluation runs.';

-- ============================================================
-- Roles (0002)
-- ============================================================
COMMENT ON ROLE seahorse_owner    IS 'NOLOGIN owner of all Seahorse schemas and tables. Prevents any application from connecting as table owner or bypassing RLS.';
COMMENT ON ROLE seahorse_migrator IS 'Migration runner role (member of seahorse_owner, NOBYPASSRLS). Only role allowed to apply schema DDL.';
COMMENT ON ROLE seahorse_api      IS 'Rust HTTP/MCP API role (NOBYPASSRLS). Reads memory/knowledge, appends outcomes and lookup logs, queues retain jobs.';
COMMENT ON ROLE seahorse_worker   IS 'Background retain worker role (NOBYPASSRLS). Writes retained memories, embeddings, links, and outbox events; cannot update/delete outcomes.';
COMMENT ON ROLE seahorse_reader   IS 'Read-only evaluation and reporting role (NOBYPASSRLS). SELECT only across memory, knowledge, and recall_log.';

-- ============================================================
-- memory.domain (0003)
-- ============================================================
COMMENT ON TABLE  memory.domain             IS 'Master catalog of business domains and hierarchy levels (org -> domain) used for multi-tenant RLS isolation.';
COMMENT ON COLUMN memory.domain.domain_id   IS 'Compact 2-byte smallint surrogate key (0=org, 1=payments, 2=catalog). Keeps 7 domain-scoped tables, indexes, and RLS checks lean.';
COMMENT ON COLUMN memory.domain.name        IS 'Unique domain slug matching verified auth token claims (e.g., claims, provider).';
COMMENT ON COLUMN memory.domain.scope_level IS 'Hierarchy grain (org or domain; enterprise-extensible to team and user without redesigning downstream tables).';
COMMENT ON COLUMN memory.domain.parent_id   IS 'Self-referencing FK to parent scope (claims and provider roll up to 0=org; NULL for root org).';

-- ============================================================
-- memory.item (0004, RLS 0006)
-- ============================================================
COMMENT ON TABLE  memory.item            IS 'Permanent logical identity table: exactly one row per memory ever. Enables real FKs from memory.outcome and knowledge.link despite bitemporal versioning in memory.record (ADR-003).';
COMMENT ON COLUMN memory.item.memory_id  IS 'PostgreSQL 18 time-ordered UUIDv7 uniquely identifying one logical memory across all its versions.';
COMMENT ON COLUMN memory.item.domain_id  IS 'Owning business domain (FK -> memory.domain). Part of composite UNIQUE (memory_id, domain_id, kind) preventing version drift.';
COMMENT ON COLUMN memory.item.kind       IS 'Memory kind: learning (provisional reusable lesson) or episode (single run record).';
COMMENT ON COLUMN memory.item.created_at IS 'UTC timestamp when this memory was first created.';
COMMENT ON POLICY item_by_domain ON memory.item IS 'Forced RLS policy: restricts reads (USING) and writes (WITH CHECK) to transaction-local seahorse.domains; fails closed (0 rows) when unset.';

-- ============================================================
-- memory.record (0004, RLS 0006, text search 0008, vector 0009)
-- ============================================================
COMMENT ON TABLE  memory.record                 IS 'Bitemporal version history for learnings and episodes. Updates close recorded_period on the old row and insert a new version; never overwritten in place.';
COMMENT ON COLUMN memory.record.row_id          IS 'Surrogate primary key unique to one physical version row.';
COMMENT ON COLUMN memory.record.memory_id       IS 'Logical memory ID shared across all versions (composite FK -> memory.item).';
COMMENT ON COLUMN memory.record.kind            IS 'learning (reusable lesson, confidence derived from memory.outcome) or episode (single run history).';
COMMENT ON COLUMN memory.record.domain_id       IS 'Business domain scoping RLS and partial indexes (composite FK -> memory.item).';
COMMENT ON COLUMN memory.record.status          IS 'Lifecycle status: active, retired, or promoted (promoted only after Phase 5 governance into the Enterprise Knowledge/Context Layer).';
COMMENT ON COLUMN memory.record.body            IS 'Standalone plain-English lesson or episode summary (no raw transcripts). Source for generated tsv column.';
COMMENT ON COLUMN memory.record.content_hash    IS 'SHA-256 digest of normalized body; enforces idempotent writes via partial unique index record_current_hash.';
COMMENT ON COLUMN memory.record.source_refs     IS 'Run IDs or conversation IDs that produced or corroborated this memory (e.g., run:payments-001).';
COMMENT ON COLUMN memory.record.context_refs        IS 'Authoritative Context Layer doc/entity IDs this memory was grounded in (e.g., doc@123). Enterprise Knowledge/Context Layer always overrides memory on conflict.';
COMMENT ON COLUMN memory.record.promoted_ref    IS 'Authoritative Context Layer reference assigned once promoted in Phase 5 (NULL until promoted).';
COMMENT ON COLUMN memory.record.valid_period    IS 'Half-open [start, end) tstzrange for when this fact was true in the real world (world time).';
COMMENT ON COLUMN memory.record.recorded_period IS 'Half-open [start, end) tstzrange for when the database held this version (system time; lower()=insert ts, upper_inf()=current).';
COMMENT ON COLUMN memory.record.embedding       IS '768-dim semantic embedding matching nomic-embed-text (ADR-004); queried with cosine distance <=> via HNSW.';
COMMENT ON COLUMN memory.record.embedding_model IS 'Model identifier that generated embedding; prevents silently mixing incompatible vector spaces.';
COMMENT ON COLUMN memory.record.tsv             IS 'STORED generated English tsvector (PG18 defaults generated columns to VIRTUAL, which cannot carry a GIN index).';

COMMENT ON CONSTRAINT record_no_bitemporal_overlap ON memory.record IS 'GiST exclusion constraint (powered by btree_gist): mathematically forbids two versions of the same memory_id from overlapping in both valid_period and recorded_period.';
COMMENT ON INDEX memory.record_current_hash    IS 'Partial unique B-tree index on (domain_id, kind, content_hash) for current rows only; enforces idempotent writes without blocking historical versions.';
COMMENT ON INDEX memory.record_domain_tsv_gin  IS 'Partial composite GIN index on (domain_id, tsv) using btree_gin for fast domain-scoped full-text keyword search on current rows.';
COMMENT ON INDEX memory.record_emb_hnsw        IS 'Partial HNSW cosine index (vector_cosine_ops, m=16, ef_construction=64) on current non-null embeddings. Portable baseline (ADR-002); recall transactions set hnsw.iterative_scan=relaxed_order for Azure 0.8.7 compatibility.';
COMMENT ON POLICY record_by_domain ON memory.record IS 'Forced RLS policy: restricts reads (USING) and writes (WITH CHECK) to transaction-local seahorse.domains; fails closed when unset.';

-- ============================================================
-- memory.outcome & memory.learning_evidence (0007)
-- ============================================================
COMMENT ON TABLE  memory.outcome              IS 'Append-only ledger of human-confirmed run outcomes. UPDATE/DELETE/TRUNCATE revoked from app roles and blocked by trigger outcome_append_only.';
COMMENT ON COLUMN memory.outcome.outcome_id   IS 'Sequential primary key for each confirmation event.';
COMMENT ON COLUMN memory.outcome.learning_id  IS 'FK -> memory.item(memory_id) for the learning being evaluated.';
COMMENT ON COLUMN memory.outcome.episode_id   IS 'FK -> memory.item(memory_id) for the specific run providing evidence; UNIQUE(learning_id, episode_id) prevents retry double-counting.';
COMMENT ON COLUMN memory.outcome.domain_id    IS 'Business domain scoping RLS on outcome rows (FK -> memory.domain).';
COMMENT ON COLUMN memory.outcome.result       IS 'Human verdict: success or failure.';
COMMENT ON COLUMN memory.outcome.confirmed_by IS 'Engineer or operator identity who confirmed the run outcome.';
COMMENT ON COLUMN memory.outcome.confirmed_at IS 'UTC timestamp when the verdict was recorded.';
COMMENT ON INDEX  memory.outcome_learning_id_idx IS 'B-tree index accelerating per-learning aggregation in memory.learning_evidence.';
COMMENT ON TRIGGER outcome_append_only ON memory.outcome IS 'Defense-in-depth BEFORE UPDATE OR DELETE trigger rejecting any mutation of outcome history.';
COMMENT ON POLICY outcome_by_domain ON memory.outcome IS 'Forced RLS policy isolating outcome reads and writes to transaction-local seahorse.domains.';

COMMENT ON VIEW   memory.learning_evidence                IS 'Confidence evidence per learning (successes, failures, last_confirmed). Uses WITH (security_invoker = true) so caller RLS on memory.outcome is enforced instead of bypassed.';
COMMENT ON COLUMN memory.learning_evidence.learning_id    IS 'Logical learning memory_id (LEFT JOIN onto memory.record.memory_id during recall).';
COMMENT ON COLUMN memory.learning_evidence.successes      IS 'Count of confirmed success outcomes visible in the caller domains.';
COMMENT ON COLUMN memory.learning_evidence.failures       IS 'Count of confirmed failure outcomes visible in the caller domains.';
COMMENT ON COLUMN memory.learning_evidence.last_confirmed IS 'Timestamp of the most recent confirmation for this learning.';

-- ============================================================
-- agent_state.session_state (0005, RLS 0006)
-- ============================================================
COMMENT ON TABLE  agent_state.session_state              IS 'Short-lived per-session agent working scratchpad, separate from durable memory.record learnings.';
COMMENT ON COLUMN agent_state.session_state.session_id   IS 'Agent session identifier; part of PostgreSQL 18 temporal primary key (session_id, valid_period WITHOUT OVERLAPS).';
COMMENT ON COLUMN agent_state.session_state.domain_id    IS 'Owning business domain scoping RLS (FK -> memory.domain).';
COMMENT ON COLUMN agent_state.session_state.state        IS 'Flexible JSONB working state for the active session.';
COMMENT ON COLUMN agent_state.session_state.valid_period IS 'Active timeline window for this state snapshot; PG18 WITHOUT OVERLAPS forbids overlapping intervals per session_id.';
COMMENT ON COLUMN agent_state.session_state.updated_at   IS 'UTC timestamp of the last update.';
COMMENT ON POLICY session_state_by_domain ON agent_state.session_state IS 'Forced RLS policy isolating session state to transaction-local seahorse.domains.';
