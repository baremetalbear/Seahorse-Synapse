# Developer Guide: Seahorse Episodic Memory POC

Hands-on, step-by-step build guide for **Seahorse** — an enterprise episodic memory store built **PostgreSQL 18.7 first** (with **pgvector 1.0.0**, **Apache AGE 1.8.0**, `pg_trgm`, `btree_gist`, `btree_gin`, `pgaudit`, `pg_cron`, pure SQL tests, **no Python**), and **Rust second** (`axum` + `sqlx` + `reqwest` for local Ollama + `rmcp` for MCP).

This guide gives you the exact build order, pinned versions, folder layout, starter snippets with intentional `TODO` gaps, verification checks, and traps to avoid. Deeper architectural rationale lives in [`01-extension-request.md`](01-extension-request.md)–[`04-api-contract.md`](04-api-contract.md); extended study modules live in [`05-learning-guide-postgres.md`](05-learning-guide-postgres.md) and [`06-learning-guide-rust-api.md`](06-learning-guide-rust-api.md).

---

## Goal

Build, verify, and be able to explain every layer of an enterprise-grade episodic memory store on PostgreSQL so you can lead the team's production implementation on Azure Database for PostgreSQL flexible server.

**Phase 1 (PostgreSQL) is done when** every SQL test in `db/tests/` passes on a fresh container:

1. PostgreSQL 18.7 boots with `vector` (1.0.0), `age` (1.8.0), `pg_trgm`, `btree_gist`, `btree_gin`, `pgaudit`, and `pg_cron` installed and surviving restart.
2. `memory.item` + `memory.record` store learnings and episodes with bitemporal ranges (`valid_period`, `recorded_period`), reject overlapping versions, and answer all three "as-of" time questions (rows A, B, C).
3. Row-level security (`seahorse.domains`) is default-deny and blocks cross-domain reads and writes on all domain-scoped tables.
4. `memory.outcome` is append-only and `memory.learning_evidence` (`security_invoker = true`) updates counts without exposing other domains.
5. Keyword search (GIN `tsvector`), semantic search (pgvector 1.0.0 HNSW), fuzzy name matching (`pg_trgm`), and multi-hop graph traversal (AGE Cypher + `WITH RECURSIVE` parity) all return expected rows and fuse via Reciprocal Rank Fusion (RRF, `k = 60`).
6. A pinned multi-stage `Containerfile` builds with zero compilers in the runtime image, and `pgAudit` logs retention deletes from `pg_cron`.

**Phase 2 (Rust + Ollama + MCP) is done when:**

1. `seahorse-api` and `seahorse-worker` load `db/queries/*.sql` unchanged, enforce domain isolation from bearer tokens + `set_config(..., true)`, and embed/extract using local Ollama (or Kimi).
2. End-to-end loop runs: `POST /v1/retain` → worker writes episode/learning/outcome/outbox → `POST /v1/recall` returns the learning ranked first → `POST /v1/outcomes` raises its success count → `GET /v1/learnings/{id}/history` shows versions.
3. All four MCP tools (`recall`, `retain_run`, `record_outcome`, `get_learning`) work over stdio and Streamable HTTP (`/mcp`) behind auth.

**Out of scope:** Python (`py/` removed), `pgvectorscale` (maintenance mode upstream, absent on Azure), RL fine-tuning (future state), SSO/Entra ID in local POC (dev tokens first), real production or regulated data (synthetic data only).

---

## Setup

Install these tools before writing code and run each check.

| Tool | Purpose | Check |
| --- | --- | --- |
| Podman or Docker | Runs PostgreSQL 18.7 container cleanly | `podman --version` or `docker --version` |
| `psql` (or container `psql`) | Runs migrations and SQL tests | `psql --version` |
| Rust **1.94.0+** (`rustup`) | Phase 2 API, worker, MCP (`sqlx 0.9.1` MSRV is 1.94) | `rustc --version` and `cargo --version` |
| Ollama (Phase 2) | Local LLM + embedding model (swappable later for enterprise-approved models / Kimi) | `ollama list` |

```bash
# Copy environment template (never commit .env)
cp .env.example .env

# Verify container engine detection (provided script)
make engine

# Phase 2 only: pull a local embedding model and a small instruct LLM
ollama pull nomic-embed-text
ollama pull qwen2.5:7b
```

---

## Stack & Pinned Versions

| Component | Local POC Pin | Azure PG 18 Flexible Server | Notes |
| --- | --- | --- | --- |
| PostgreSQL | **18.7** | 18.6+ | PG18 adds `uuidv7()`, `WITHOUT OVERLAPS`, `RETURNING OLD/NEW`, and mounts data at `/var/lib/postgresql` |
| `vector` (pgvector) | **1.0.0** (verified in `trixie-pgdg`) | 0.8.7 | **1.0.0 defaults `hnsw.iterative_scan` to `strict_order`** (verified live). Azure `0.8.7` defaults to `off`, so still set `SET LOCAL hnsw.iterative_scan = relaxed_order;` per recall transaction for Azure portability |
| `age` (Apache AGE) | **1.8.0** (PG18) | 1.8.1 | Multi-hop graph queries via `cypher()`. Needs `shared_preload_libraries` + `ag_catalog` on `search_path` |
| `pg_trgm`, `btree_gist`, `btree_gin`, `pg_stat_statements` | Contrib (PG 18.7) | Supported | Must be allowlisted in `azure.extensions` on Azure |
| `pgaudit` | **18.0** | 18.0 | Needs `shared_preload_libraries`; logs writes, deletes, role changes |
| `pg_cron` | **1.6.6+** | 1.6 | Needs `shared_preload_libraries`; lives in one database per cluster |
| `pg_diskann` | Not in POC | 0.6.6 (Azure only) | Optional production index swap if HNSW memory/latency hits limits |

**Rust crates (Phase 2, pinned in `api/Cargo.toml`):** `tokio 1.54.1`, `axum 0.8.9`, `tower 0.5.3`, `tower-http 0.7.1`, `sqlx 0.9.1`, `pgvector 0.4.2`, `reqwest 0.12`, `serde 1.0.229`, `uuid 1.29.3` (`v4`, `v7`), `time 0.3.55`, `sha2 0.11.3`, `thiserror 2.0.21`, `tracing 0.1.44`, `rmcp 3.12.1`, `schemars 1.2.3`.

---

## Folder Structure

Unbuilt migration skeletons live in `db/migrations_todo/`. **Move a file into `db/migrations/` only when you reach its step**, so `migrate.sh` never marks empty skeletons as applied.

```text
seahorse-poc/
├── compose.yaml                      # Step 1: PG 18.7 container + volume + healthcheck
├── container/
│   ├── Containerfile.dev             # Step 1: PG 18.7 + extensions
│   ├── Containerfile                 # Step 8: pinned multi-stage image (no build tools)
│   ├── conf/seahorse.conf            # Step 2 & 8: preload, memory, pgAudit, pg_cron
│   └── initdb/00_bootstrap.sql       # Step 1: first-boot proof
├── scripts/
│   ├── engine.sh                     # Provided: Podman/Docker detector
│   ├── up.sh, down.sh, reset.sh, psql.sh  # Step 1
│   ├── migrate.sh, test.sh           # Step 1: idempotent SQL migrator & SQL test runner
│   └── scan_image.sh                 # Step 8: no-build-tools & version check
├── db/
│   ├── migrations/                   # Applied migrations (move from migrations_todo/ as you build)
│   ├── migrations_todo/              # 0001..0014 templates in strict dependency order
│   ├── queries/                      # Strictly 1 SQL statement per file ($1, $2)
│   └── tests/                        # Pure SQL DO-block assertions (t00..t12)
├── api/                              # Phase 2: Rust workspace (seahorse-core, seahorse-api, seahorse-worker)
├── data/                             # Synthetic JSONL only
└── notes/                            # Module notes + decisions/ ADRs
```

---

## Data & Request Flow

1. **Retain:** Caller posts a confirmed run (`POST /v1/retain`) → API checks caller's domain (403 if forbidden) and enqueues a row in `ops.retain_job` (returns `202`). Worker claims jobs with `FOR UPDATE SKIP LOCKED`, runs quality gate, embeds via Ollama, deduplicates by `(domain_id, kind, content_hash)`, and writes `memory.item` + `memory.record` + `memory.outcome` + `ops.outbox` in **one transaction**. Graph syncs asynchronously from `knowledge.link` / `ops.outbox`.
2. **Recall:** Caller posts a question (`POST /v1/recall`) → API embeds via Ollama, opens a transaction, runs `SELECT set_config('seahorse.domains', $1, true)`, and executes `db/queries/recall_fused.sql` (semantic + keyword + fuzzy + multi-hop graph, time-filtered inside every CTE, merged by RRF `1 / (60 + rank)`), logs a question fingerprint in `recall_log.lookup`, and returns ranked results with evidence and Enterprise Knowledge/Context Layer refs.
3. **Confirm:** Caller posts an engineer's verdict (`POST /v1/outcomes`) → API verifies visibility under RLS and appends one row to `memory.outcome` + an outbox event. Nothing is updated in place; `memory.learning_evidence` computes counts on read.

---

# Phase 1: PostgreSQL Build Steps (Pure SQL, No Python)

Move each migration file from `db/migrations_todo/` to `db/migrations/` when you reach its step.

### Step 1: Container, Bootstrap & Migration/Test Runners (M0, M4)

**Purpose:** A reproducible PostgreSQL 18.7 container with all extensions available, plus idempotent `make migrate` and `make test`.

**You should produce:** `container/Containerfile.dev`, `compose.yaml`, `container/initdb/00_bootstrap.sql`, `scripts/{up,down,reset,psql,migrate,test}.sh`, `db/migrations/0001_extensions.sql`, `db/tests/t00_extensions.sql`.

Starter snippet for `db/migrations/0001_extensions.sql`:

```sql
-- Required extensions
CREATE EXTENSION IF NOT EXISTS vector;
CREATE EXTENSION IF NOT EXISTS age;
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS btree_gist;
CREATE EXTENSION IF NOT EXISTS pgaudit;

-- Optional extensions (pgvectorscale is dropped)
-- TODO: add CREATE EXTENSION IF NOT EXISTS for btree_gin, pg_cron, pg_stat_statements
```

Starter snippet for `scripts/migrate.sh` (core loop):

```bash
# Ensure tracking table exists in public (ops schema is created in 0002)
./scripts/psql.sh -v ON_ERROR_STOP=1 -c "
  CREATE TABLE IF NOT EXISTS public.schema_migrations (
    filename text PRIMARY KEY,
    applied_at timestamptz NOT NULL DEFAULT now()
  );
"
# TODO: loop over db/migrations/*.sql in sorted order.
# For each file not in public.schema_migrations:
#   run it with psql -v ON_ERROR_STOP=1 --single-transaction
#   and INSERT its filename into public.schema_migrations.
```

**Check:**

```bash
make build-dev && make reset && make migrate && make migrate && make test
./scripts/psql.sh -c "SELECT extname, extversion FROM pg_extension ORDER BY extname;"
```

The second `make migrate` applies 0 files; `t00_extensions.sql` passes; `version()` shows `18.7`.

**Read:** [Docker Hub `postgres`](https://hub.docker.com/_/postgres) (PG18 `/var/lib/postgresql` data path), [`psql`](https://www.postgresql.org/docs/18/app-psql.html) (`ON_ERROR_STOP`, `--single-transaction`), [`CREATE EXTENSION`](https://www.postgresql.org/docs/18/sql-createextension.html).

**Watch out:**
- PostgreSQL 18 container images mount data at `/var/lib/postgresql`, **not** `/var/lib/postgresql/data`.
- `age`, `pgaudit`, and `pg_cron` require `shared_preload_libraries` in `container/conf/seahorse.conf` before `CREATE EXTENSION` works.
- Never move empty templates from `db/migrations_todo/` into `db/migrations/` ahead of time — `migrate.sh` would record them as applied.

---

### Step 2: Server Config, Schemas, Roles & Core Bitemporal Schema (M1, M2, M5)

**Purpose:** Create least-privilege roles, the five schemas, `memory.item` (logical identity PK), `memory.record` (bitemporal versions with exclusion constraint), and `agent_state.session_state` (`WITHOUT OVERLAPS`).

**You should produce:** `container/conf/seahorse.conf`, `db/migrations/0002_schemas_and_roles.sql`, `0003_memory_domain.sql`, `0004_memory_item_and_record.sql`, `0005_agent_state.sql`, `db/queries/{recall_as_of_valid,recall_as_of_recorded,learning_history}.sql`, `db/tests/t04_versions.sql`.

Starter snippet for `0004_memory_item_and_record.sql`:

```sql
CREATE TABLE memory.item (
    memory_id  uuid PRIMARY KEY DEFAULT uuidv7(),
    domain_id  smallint NOT NULL REFERENCES memory.domain (domain_id),
    kind       text NOT NULL CHECK (kind IN ('learning', 'episode')),
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE memory.record (
    row_id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    memory_id       uuid NOT NULL REFERENCES memory.item (memory_id),
    kind            text NOT NULL CHECK (kind IN ('learning', 'episode')),
    domain_id       smallint NOT NULL REFERENCES memory.domain (domain_id),
    status          text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'retired', 'promoted')),
    body            text NOT NULL,
    content_hash    bytea NOT NULL,
    source_refs     text[] NOT NULL,
    context_refs        text[] NOT NULL DEFAULT '{}',
    promoted_ref    text,
    valid_period    tstzrange NOT NULL,
    recorded_period tstzrange NOT NULL DEFAULT tstzrange(now(), NULL),
    embedding       vector(768), -- match SEAHORSE_EMBED_DIM (e.g., 768 for nomic-embed-text)
    embedding_model text NOT NULL
    -- TODO: add EXCLUDE USING gist (memory_id WITH =, valid_period WITH &&, recorded_period WITH &&)
);

-- TODO: add partial UNIQUE index on (domain_id, kind, content_hash)
--       WHERE upper_inf(valid_period) AND upper_inf(recorded_period)
```

**Check:** `make migrate && make test` passes `t04_versions.sql`: inserting overlapping versions fails with SQLSTATE `23P01` (`exclusion_violation`); rows A, B, C return C for now, B for June 2026 (`valid_period @> ... AND recorded_period @> now()`), and A for Oct 15 (`valid_period @> ... AND recorded_period @> ...`).

**Read:** [Range types](https://www.postgresql.org/docs/18/rangetypes.html), [Exclusion constraints](https://www.postgresql.org/docs/18/ddl-constraints.html), [`btree_gist`](https://www.postgresql.org/docs/18/btree-gist.html), [PG18 `WITHOUT OVERLAPS`](https://www.postgresql.org/docs/18/sql-createtable.html), [`EXPLAIN`](https://www.postgresql.org/docs/18/using-explain.html).

**Watch out:**
- Use half-open `[)` range bounds (`tstzrange(start, end, '[)')`) so closing one row at `t` and opening the next at `t` does not overlap.
- `seahorse_owner` owns schemas/tables (`NOLOGIN`); `seahorse_api`, `seahorse_worker`, `seahorse_reader` never own tables and never have `BYPASSRLS`. Set `ALTER DEFAULT PRIVILEGES FOR ROLE seahorse_migrator` (or `seahorse_owner`) so future tables get grants automatically.

---

### Step 3: Row-Level Security (M3)

**Purpose:** Enforce domain isolation inside Postgres so a session with no `seahorse.domains` setting sees zero rows and cannot write to another domain.

**You should produce:** `db/migrations/0006_row_level_security.sql`, `db/tests/t02_rls.sql`.

Starter snippet for `0006_row_level_security.sql`:

```sql
ALTER TABLE memory.item   ENABLE ROW LEVEL SECURITY;
ALTER TABLE memory.item   FORCE  ROW LEVEL SECURITY;
ALTER TABLE memory.record ENABLE ROW LEVEL SECURITY;
ALTER TABLE memory.record FORCE  ROW LEVEL SECURITY;

CREATE POLICY record_by_domain ON memory.record
  TO seahorse_api, seahorse_worker, seahorse_reader
  USING (
    domain_id = ANY (string_to_array(current_setting('seahorse.domains', true), ',')::smallint[])
  )
  WITH CHECK (
    domain_id = ANY (string_to_array(current_setting('seahorse.domains', true), ',')::smallint[])
  );

-- TODO: add the matching policy for memory.item
```

**Check:** `t02_rls.sql` passes: as `seahorse_api` with no setting → 0 rows; with `set_config('seahorse.domains', '1', true)` → sees domain 1 only; inserting domain 2 raises `42501` (`insufficient_privilege`).

**Read:** [Row Security Policies](https://www.postgresql.org/docs/18/ddl-rowsecurity.html), [`set_config` / `current_setting`](https://www.postgresql.org/docs/18/functions-admin.html).

**Watch out:**
- `current_setting('seahorse.domains', true)` returns `NULL` (not an error) when unset, and `x = ANY(NULL)` evaluates to `NULL` (falsy) → safe default-deny.
- Always include `WITH CHECK` (not just `USING`) to verify cross-domain `INSERT`/`UPDATE` is blocked.

---

### Step 4: Append-Only Outcomes & Evidence View (M12)

**Purpose:** Track human confirmations in an immutable log and compute evidence counts on read without violating RLS.

**You should produce:** `db/migrations/0007_outcome_log.sql`, `db/queries/{confirm_run,learning_evidence}.sql`, `db/tests/t12_outcomes.sql`.

Starter snippet for `0007_outcome_log.sql`:

```sql
CREATE TABLE memory.outcome (
    outcome_id   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    learning_id  uuid NOT NULL REFERENCES memory.item (memory_id),
    episode_id   uuid NOT NULL REFERENCES memory.item (memory_id),
    domain_id    smallint NOT NULL REFERENCES memory.domain (domain_id),
    result       text NOT NULL CHECK (result IN ('success', 'failure')),
    confirmed_by text NOT NULL,
    confirmed_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ON memory.outcome (learning_id);

-- TODO:
-- 1. Revoke UPDATE, DELETE, TRUNCATE from seahorse_api/seahorse_worker; grant INSERT, SELECT only.
-- 2. Enable + FORCE RLS and add domain policy on memory.outcome.
-- 3. CREATE VIEW memory.learning_evidence WITH (security_invoker = true) AS ...
```

**Check:** `t12_outcomes.sql` passes: `UPDATE` as `seahorse_api` fails; domain 2 sees 0 outcomes from domain 1; 2 successes + 1 failure read as `(2, 1)` in `memory.learning_evidence`.

**Read:** [`CREATE VIEW` (`security_invoker`)](https://www.postgresql.org/docs/18/sql-createview.html), [Aggregate `FILTER`](https://www.postgresql.org/docs/18/sql-expressions.html#SYNTAX-AGGATES).

**Watch out:**
- Without `security_invoker = true`, a view executes with the view owner's permissions and **bypasses the caller's RLS**.
- Do not penalize a corrective lesson with a `failure` outcome: in `data/runs.sample.jsonl` (`run:payments-004`), the agent's attempt failed (`run_outcome: "failure"`), and the engineer supplied the corrected rule (`lesson_outcome: "success"`).

---

### Step 5: Keyword Search & Vector Search with pgvector 1.0.0 (M6, M7)

**Purpose:** Add full-text search (via `ALTER TABLE`, never editing `0004`) and a partial HNSW vector index on current rows.

**You should produce:** `db/migrations/0008_text_search.sql`, `0009_vector_indexes.sql`, `db/queries/{recall_keyword,recall_semantic}.sql`, `db/tests/{t06_text_search,t07_vectors}.sql`.

Starter snippet for `0008_text_search.sql` and `0009_vector_indexes.sql`:

```sql
-- 0008_text_search.sql
ALTER TABLE memory.record
  ADD COLUMN tsv tsvector GENERATED ALWAYS AS (to_tsvector('english', body)) STORED;

CREATE INDEX record_domain_tsv_gin ON memory.record
  USING gin (domain_id, tsv); -- uses btree_gin
```

```sql
-- 0009_vector_indexes.sql
-- TODO: create partial HNSW index on memory.record (embedding vector_cosine_ops)
--       WHERE upper_inf(valid_period) AND upper_inf(recorded_period);
```

**Check:** `t06_text_search.sql` and `t07_vectors.sql` pass. Run `SET enable_seqscan = off; EXPLAIN (ANALYZE, BUFFERS) ...` on both queries and confirm `record_domain_tsv_gin` and the HNSW index appear in the plan.

**Read:** [Full-Text Search](https://www.postgresql.org/docs/18/textsearch-controls.html), [Generated Columns (PG18 defaults to VIRTUAL)](https://www.postgresql.org/docs/18/ddl-generated-columns.html), [pgvector README & changelog](https://github.com/pgvector/pgvector/blob/master/CHANGELOG.md).

**Watch out:**
- PG18 defaults generated columns to `VIRTUAL`, which cannot be indexed by GIN — write `STORED` explicitly.
- Verified live: `pgvector 1.0.0` defaults `hnsw.iterative_scan` to `strict_order`, while Azure `0.8.7` defaults to `off`. Still set `SET LOCAL hnsw.iterative_scan = relaxed_order;` in every recall transaction so domain-filtered recall behaves identically on Azure.

---

### Step 6: Multi-Hop Graph (Apache AGE + Recursive SQL) & Fuzzy Names (M9)

**Purpose:** Support 2–3 hop entity/memory traversal with relational `knowledge.link` as the rebuildable source of truth, plus `pg_trgm` fuzzy entity matching.

**You should produce:** `db/migrations/0010_knowledge.sql`, `0011_age_graph.sql`, `db/queries/{recall_fuzzy,recall_graph_cypher,recall_graph_sql}.sql`, `db/tests/t09_graph.sql`.

Starter snippet for `0011_age_graph.sql` and Cypher parameterization:

```sql
LOAD 'age';
SET search_path = ag_catalog, "$user", public;
SELECT create_graph('seahorse');

-- TODO:
-- 1. Create vertex labels ('Entity', 'Memory') and edge labels ('MENTIONS', 'RELATES_TO', 'NEXT').
-- 2. Grant USAGE on schema ag_catalog and schema seahorse (and SELECT/INSERT/UPDATE/DELETE on graph tables) to app roles.
-- 3. Write a PL/pgSQL rebuild function that repopulates the graph from knowledge.link.
```

**Check:** `t09_graph.sql` passes: (1) linking to a nonexistent `memory_id` fails FK check, (2) a 2–3 hop Cypher query returns the exact same `memory_id` set as `recall_graph_sql.sql` (`WITH RECURSIVE ... CYCLE`), (3) a misspelled entity name matches via `pg_trgm`, and (4) cross-domain graph results are filtered out when joined back to `memory.record`.

**Read:** [Apache AGE docs](https://age.apache.org/), [AGE on Azure](https://learn.microsoft.com/en-us/azure/postgresql/azure-ai/generative-ai-age-overview), [`pg_trgm`](https://www.postgresql.org/docs/18/pgtrgm.html), [`WITH RECURSIVE` & `CYCLE`](https://www.postgresql.org/docs/18/queries-with.html#QUERIES-WITH-RECURSIVE).

**Watch out:**
- `cypher()` parameter passing requires a **bare prepared parameter (`$1`)** typed as `agtype` — never string-interpolate values into Cypher, and never write `$1::agtype` (AGE rejects casts on the parameter argument).
- Always join graph-returned `memory_id`s back to `memory.record` so RLS and bitemporal filters apply uniformly.

---

### Step 7: Ops Tables, Transactional Retain & Fused Recall (M10, M11)

**Purpose:** Wire the transactional retain write (`memory.item` + `memory.record` + `memory.outcome` + `ops.outbox` in one statement), the `SKIP LOCKED` job queue, domain-scoped RLS on `ops.retain_job` and `recall_log.lookup`, and Reciprocal Rank Fusion (`recall_fused.sql`).

**You should produce:** `db/migrations/0012_ops_and_recall_log.sql`, `db/queries/{retain_run,change_memory,recall_fused}.sql`.

Starter snippet for `db/queries/recall_fused.sql` (structure):

```sql
WITH semantic AS (
  SELECT memory_id, row_id, row_number() OVER (ORDER BY embedding <=> $1) AS rnk
  FROM memory.record
  WHERE upper_inf(valid_period) AND upper_inf(recorded_period)
  ORDER BY embedding <=> $1
  LIMIT 50
),
keyword AS (
  SELECT memory_id, row_id, row_number() OVER (ORDER BY ts_rank_cd(tsv, q) DESC) AS rnk
  FROM memory.record, websearch_to_tsquery('english', $2) AS q
  WHERE tsv @@ q AND upper_inf(valid_period) AND upper_inf(recorded_period)
  ORDER BY ts_rank_cd(tsv, q) DESC
  LIMIT 50
)
-- TODO:
-- 1. Add fuzzy and graph CTEs (or parameterize optional channels).
-- 2. UNION ALL hits and GROUP BY memory_id, row_id:
--    sum(1.0 / ($3 + rnk)) AS score, array_agg(channel ORDER BY channel) AS found_by
-- 3. LEFT JOIN memory.learning_evidence ON learning_id = memory_id.
-- 4. ORDER BY score DESC LIMIT $4.
```

**Check:** Test `retain_run.sql`, `change_memory.sql`, and `recall_fused.sql` directly via `psql` using `PREPARE` / `EXECUTE`:
- Retaining the same `(domain, kind, content_hash)` twice leaves 1 learning and 1 outbox row.
- Fixed rank inputs reproduce RRF scores `2/61`, `2/62`, `1/63` (`k = 60`).
- `change_memory.sql` uses PG18 `RETURNING OLD.*, NEW.*` to populate the outbox event.

**Read:** [Data-modifying CTEs](https://www.postgresql.org/docs/18/queries-with.html#QUERIES-WITH-MODIFYING), [`FOR UPDATE SKIP LOCKED`](https://www.postgresql.org/docs/18/sql-select.html#SQL-FOR-UPDATE-SHARE), [RRF Paper (Cormack et al., 2009)](https://cormack.uwaterloo.ca/cormacksigir09-rrf.pdf).

---

### Step 8: Audit, Scheduled Retention & Hardened Image (M13, M14)

**Purpose:** Enable `pgAudit` write/delete/role logging, schedule retention cleanup with `pg_cron`, and build the pinned multi-stage `container/Containerfile` ready for a Nexus scan.

**You should produce:** `db/migrations/0013_audit_and_jobs.sql`, `container/Containerfile`, `scripts/scan_image.sh`.

**Check:** `make build && make scan` proves: (1) zero compilers (`gcc`, `make`, `clang`) in the final image, (2) `extversion` matches pins (`vector 1.0.0`, `age 1.8.0`, `pgaudit 18.0`, `pg_cron 1.6.6+`), (3) `make test` passes against `SEAHORSE_IMAGE=seahorse-pg:pinned`, and (4) a scheduled `pg_cron` retention delete appears in the Postgres log with pgAudit's prefix.

**Read:** [Docker multi-stage builds](https://docs.docker.com/build/building/multi-stage/), [pgAudit](https://github.com/pgaudit/pgaudit), [pg_cron](https://github.com/citusdata/pg_cron).

---

# Phase 2: Rust Memory API, Ollama & MCP (After Phase 1 Passes)

Start Phase 2 only after `make test` is green on Phase 1. Run `make api-check` first to confirm Rust 1.94+ compiles the skeleton cleanly.

### Step 9: Service Shell, Config & Error Contract (R0–R4)

**Purpose:** Boot `seahorse-api` with `GET /healthz`, `GET /readyz`, structured JSON errors (`04-api-contract.md`), and graceful shutdown on `SIGTERM`/Ctrl-C.

**You should produce:** `seahorse-core/src/{config,error,types}.rs`, `seahorse-api/src/{main,app,state,error,routes/health}.rs`, `seahorse-api/tests/health.rs`.

**Check:** `cargo test -p seahorse-api --test health` passes (remove `#[ignore]`); `GET /readyz` returns `200` with DB up and `503` in the contract error shape with DB stopped.

---

### Step 10: `sqlx`, Domain-Scoped Transactions & Ollama Embedder (R5)

**Purpose:** Load `db/queries/*.sql` unchanged via `include_str!("../../../../db/queries/...")`, wrap every DB call in a transaction that executes `SELECT set_config('seahorse.domains', $1, true)`, and implement `OllamaEmbedder` (`reqwest` POST to `/api/embed`).

Starter snippet for `seahorse-core/src/db.rs`:

```rust
pub async fn begin_scoped<'a>(
    pool: &sqlx::PgPool,
    domain_ids: &[i16],
) -> Result<sqlx::Transaction<'a, sqlx::Postgres>, sqlx::Error> {
    let mut tx = pool.begin().await?;
    let csv = domain_ids
        .iter()
        .map(i16::to_string)
        .collect::<Vec<_>>()
        .join(",");
    // TODO: execute SELECT set_config('seahorse.domains', $1, true) on &mut *tx
    Ok(tx)
}
```

**Check:** `cargo test -p seahorse-core --test db_scope` proves: no setting = 0 rows, domain 2 sees no domain 1 rows, and the setting does not leak to the next transaction on the same pooled connection.

**Watch out:** `SET LOCAL` does not accept `$1` bind parameters — always use `SELECT set_config('seahorse.domains', $1, true)`.

---

### Step 11: Recall, Retain Worker, Outcomes & Learnings (R6–R8)

**Purpose:** Implement `POST /v1/recall`, `POST /v1/retain`, `GET /v1/jobs/{job_id}`, `seahorse-worker` (job loop + deterministic gate + Ollama extraction/embedding), `POST /v1/outcomes`, and `GET /v1/learnings/{memory_id}`.

**Check:** `tests/{recall,retain,outcomes}.rs` pass against the container DB. Confirming a learning from another domain returns `404` (never `403`, so existence is not leaked).

---

### Step 12: Auth, Tracing, Limits & History/Graph (R9–R11, API Phase 5)

**Purpose:** Bearer token extractor (`FromRequestParts`) mapping tokens → caller + permitted domains (never trusting domains from request body), `x-request-id` + JSON tracing (redacting tokens and question text), body/timeout/concurrency limits, plus `as_of` recall and `GET /v1/learnings/{id}/history` (`learning_history.sql`).

**Check:** `tests/auth.rs` passes; oversized body returns `413`; `/history` returns rows A, B, C with open upper bounds serialized as `null`.

---

### Step 13: Real-Model Evaluation (M15)

**Purpose:** Run `0014_evaluation.sql` and a Rust eval binary/test against 20–30 synthetic conversations and 10–15 questions (including exact-code, `as_of`, `domain_denied`, and 2–3 hop questions) using real Ollama embeddings.

**Check:** `ops.eval_run` and `ops.eval_result` record `recall@k`, MRR, and p50/p95 latency with `git_sha` and config; benchmark AGE Cypher vs `WITH RECURSIVE` and record the decision in `notes/decisions/`.

---

### Step 14: MCP Server (stdio & Streamable HTTP), API Image & Capstone (R12–R15, M16)

**Purpose:** Expose `recall`, `retain_run`, `record_outcome`, `get_learning` via `rmcp 3.12.1` (stdio first, then Streamable HTTP at `/mcp` behind auth), build `api/Containerfile` (multi-stage, no Rust toolchain in runtime), and run the SME design-defense prompt.

**Check:**
- `make api-test && cargo fmt --check && cargo clippy --workspace` pass with zero `#[ignore]` tests.
- MCP Inspector lists all 4 tools with valid JSON schemas; `/mcp` without a bearer token returns `401`.
- End-to-end demo runs cleanly from `make reset && make migrate` through recall → retain → confirm → recall.

---

## Concepts to Learn (80/20 Reference)

| Concept | Step | Official Page |
| --- | --- | --- |
| MVCC, WAL, `EXPLAIN (ANALYZE, BUFFERS)` | 2 | [MVCC](https://www.postgresql.org/docs/18/mvcc.html), [Using EXPLAIN](https://www.postgresql.org/docs/18/using-explain.html) |
| Range types, `btree_gist`, `WITHOUT OVERLAPS` | 2 | [Range types](https://www.postgresql.org/docs/18/rangetypes.html), [CREATE TABLE](https://www.postgresql.org/docs/18/sql-createtable.html) |
| Roles, `FORCE RLS`, `set_config` | 3, 10 | [Row Security Policies](https://www.postgresql.org/docs/18/ddl-rowsecurity.html), [Admin Functions](https://www.postgresql.org/docs/18/functions-admin.html) |
| `security_invoker` views & `FILTER` | 4 | [CREATE VIEW](https://www.postgresql.org/docs/18/sql-createview.html) |
| FTS (`tsvector`, `websearch_to_tsquery`, `btree_gin`) | 5 | [Full-Text Search](https://www.postgresql.org/docs/18/textsearch-controls.html) |
| `pgvector` 1.0.0 HNSW & iterative scans | 5 | [pgvector GitHub](https://github.com/pgvector/pgvector) |
| Apache AGE `cypher()`, `agtype`, `WITH RECURSIVE` | 6 | [Apache AGE](https://age.apache.org/), [Recursive Queries](https://www.postgresql.org/docs/18/queries-with.html#QUERIES-WITH-RECURSIVE) |
| Data-modifying CTEs & `SKIP LOCKED` | 7 | [WITH Queries](https://www.postgresql.org/docs/18/queries-with.html#QUERIES-WITH-MODIFYING) |
| Rust ownership, `Result`/`?`, Tokio async | 9–10 | [The Rust Book](https://doc.rust-lang.org/book/), [Tokio Tutorial](https://tokio.rs/tokio/tutorial) |
| `axum 0.8`, `sqlx 0.9`, `rmcp 3.12` | 9–14 | [axum](https://docs.rs/axum/0.8.9/axum/), [sqlx](https://docs.rs/sqlx/0.9.1/sqlx/), [rmcp](https://docs.rs/rmcp/3.12.1/rmcp/) |

---

## Common Mistakes & When to Stop and Ask

### Common mistakes

- **Mounting `/var/lib/postgresql/data` on PG18** instead of `/var/lib/postgresql`.
- **Putting empty migration files into `db/migrations/`** — `migrate.sh` records them as applied and skips your SQL later.
- **Editing an already-applied migration** instead of adding the next numbered file (e.g., adding `tsv` in `0008`).
- **Putting two SQL queries in one `db/queries/*.sql` file** — breaks `sqlx::query(include_str!(...))`.
- **Connecting as table owner / superuser / `BYPASSRLS`** — silently disables RLS.
- **Omitting `security_invoker = true` on views** — bypasses caller RLS.
- **Interpolating strings into AGE `cypher()`** or writing `$1::agtype` — SQL/Cypher injection or AGE syntax rejection.
- **Writing anything to `stdout` in MCP stdio mode** — corrupts the JSON-RPC stream (all logs must go to `stderr`).
- **Using `axum` `:id` syntax** — `axum 0.8` uses `/{id}`.

### Stop and ask (or log a blocker in `notes/decisions/`)

- Stuck on one Postgres/AGE/Rust error for > 1 hour after reading the full error and pinned-version docs.
- Any request to load real customer, production, or regulated data (hard stop — synthetic data only).
- Enterprise platform / approved model decisions (log in `docs/02-requirements.md` and keep building locally with Ollama).

---

## AI Tutor Prompt

Your coding agent automatically reads [`../AGENTS.md`](../AGENTS.md) (via `CLAUDE.md`) and [`../PROGRESS.md`](../PROGRESS.md). Use the ready-made session prompts in [`../TUTOR_PROMPTS.md`](../TUTOR_PROMPTS.md) — start every session with Prompt 2 ("Start a session").
