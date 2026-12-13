# Seahorse POC — Data Dictionary & Lineage

Living catalog of every table, column, constraint, index, and relationship in Seahorse's PostgreSQL 18.7 database. Updated after each migration.

- **Current coverage:** Migrations `0001`–`0013` + `0015`–`0017` (**Phase 1 PostgreSQL + Batches 1 & 2 hardening live** on `seahorse-pg:pinned`).
- **Source of truth:** `db/migrations/*.sql` (never edit applied migrations; add new forward migrations).
- **Visual tools:** Renders directly in GitHub/VS Code via Mermaid below. Later we can point **Atlas** or **pgModeler** at `127.0.0.1:5433` to inspect the live catalog and generate formal ER diagrams.

---

## 1. Entity-Relationship Diagram (Mermaid)

```mermaid
erDiagram
    MEMORY_DOMAIN {
        smallint domain_id PK
        text name UK
        text scope_level "org | domain"
        smallint parent_id FK "self -> memory.domain"
    }

    MEMORY_ITEM {
        uuid memory_id PK "uuidv7()"
        smallint domain_id FK
        text kind "learning | episode"
        timestamptz created_at
    }

    MEMORY_RECORD {
        bigint row_id PK "identity"
        uuid memory_id FK "composite FK -> memory.item"
        smallint domain_id FK
        text kind "learning | episode"
        text status "active | retired | promoted"
        text body
        bytea content_hash "SHA-256"
        text_arr source_refs
        text_arr context_refs
        text promoted_ref
        tstzrange valid_period
        tstzrange recorded_period
        vector_768 embedding "HNSW cosine"
        text embedding_model
        tsvector tsv "STORED generated, GIN"
    }

    MEMORY_OUTCOME {
        bigint outcome_id PK "identity"
        uuid learning_id FK "-> memory.item"
        uuid episode_id FK "-> memory.item"
        smallint domain_id FK
        text result "success | failure"
        text confirmed_by
        timestamptz confirmed_at
    }

    AGENT_SESSION_STATE {
        uuid session_id PK "temporal PK WITHOUT OVERLAPS"
        smallint domain_id FK
        jsonb state
        tstzrange valid_period PK "WITHOUT OVERLAPS"
        timestamptz updated_at
    }

    KNOWLEDGE_ENTITY {
        uuid entity_id PK "uuidv7()"
        smallint domain_id FK
        text entity_type "person | system | process | term | doc"
        text name "GIN pg_trgm fuzzy"
        text_arr aliases
        text context_id
        timestamptz created_at
    }

    KNOWLEDGE_LINK {
        bigint link_id PK "identity"
        smallint domain_id FK
        uuid memory_id FK "-> memory.item (nullable)"
        uuid src_entity_id FK "same-domain FK -> knowledge.entity"
        uuid dst_entity_id FK "same-domain FK -> knowledge.entity"
        text relation
        tstzrange valid_period
        tstzrange recorded_period
    }

    OPS_RETAIN_JOB {
        uuid job_id PK "uuidv7()"
        smallint domain_id FK
        text status "queued | running | succeeded | failed"
        jsonb payload
        jsonb result
        text error
        smallint attempts
        timestamptz created_at
        timestamptz updated_at
    }

    OPS_OUTBOX {
        bigint event_id PK "identity"
        uuid aggregate_id
        text event_type
        jsonb payload
        timestamptz created_at
        timestamptz published_at
    }

    OPS_RETAIN_GATE_RESULT {
        bigint gate_id PK "identity"
        bytea candidate_hash "SHA-256 only"
        smallint domain_id FK
        text kind "learning | episode"
        text stage "deterministic | judge"
        text verdict "pass | rewrite | reject"
        uuid memory_id FK "-> memory.item (nullable)"
        timestamptz created_at
    }

    RECALL_LOG_LOOKUP {
        uuid lookup_id PK "uuidv7()"
        smallint domain_id FK
        text caller
        bytea query_fingerprint "SHA-256 only"
        uuid_arr result_memory_ids
        text_arr channels
        integer latency_ms
        text feedback "helpful | unhelpful"
        timestamptz created_at
    }

    MEMORY_DOMAIN ||--o{ MEMORY_DOMAIN : "parent_id (org -> domain)"
    MEMORY_DOMAIN ||--o{ MEMORY_ITEM : "scopes"
    MEMORY_DOMAIN ||--o{ MEMORY_RECORD : "scopes (RLS)"
    MEMORY_DOMAIN ||--o{ MEMORY_OUTCOME : "scopes (RLS)"
    MEMORY_DOMAIN ||--o{ AGENT_SESSION_STATE : "scopes (RLS)"
    MEMORY_DOMAIN ||--o{ KNOWLEDGE_ENTITY : "scopes (RLS)"
    MEMORY_DOMAIN ||--o{ KNOWLEDGE_LINK : "scopes (RLS, same-domain)"
    MEMORY_DOMAIN ||--o{ OPS_RETAIN_JOB : "scopes (RLS)"
    MEMORY_DOMAIN ||--o{ OPS_RETAIN_GATE_RESULT : "scopes"
    MEMORY_DOMAIN ||--o{ RECALL_LOG_LOOKUP : "scopes (RLS)"
    MEMORY_ITEM ||--|{ MEMORY_RECORD : "has bitemporal versions"
    MEMORY_ITEM ||--o{ MEMORY_OUTCOME : "learning_id (evidence for)"
    MEMORY_ITEM ||--o{ MEMORY_OUTCOME : "episode_id (proven by run)"
    MEMORY_ITEM ||--o{ KNOWLEDGE_LINK : "memory_id (mentions / grounded_in)"
    MEMORY_ITEM ||--o{ OPS_RETAIN_GATE_RESULT : "memory_id (when passed)"
    KNOWLEDGE_ENTITY ||--o{ KNOWLEDGE_LINK : "src_entity_id"
    KNOWLEDGE_ENTITY ||--o{ KNOWLEDGE_LINK : "dst_entity_id"
```

---

## 2. Data-Flow & Lineage Sequence

```text
[1. RETAIN (write path — single transaction)]
  Verified Auth Token ──► memory.domain (map name → domain_id, e.g. '0,1')
                            │
                            ▼
  set_config('seahorse.domains', '0,1', true)
                            │
       ┌────────────────────┴────────────────────┐
       ▼                                         ▼
  memory.item (1 permanent ID card)        knowledge.entity (0010)
       │                                         │
       ├──► memory.record (bitemporal v1 +       └──► knowledge.link (0010)
       │      embedding vector(768) + auto tsv)       ──► Apache AGE graph (0011)
       ├──► memory.outcome (initial human verdict)
       └──► ops.outbox (event row, 0012)

[2. RECALL (read path — single transaction)]
  Question ──► Ollama embedder (vector(768)) + websearch_to_tsquery + pg_trgm + AGE
                    │
                    ▼  (Forced RLS hides all unauthorized domains automatically)
               memory.record (current rows: upper_inf(valid) & upper_inf(recorded))
                    │
                    ├── Channel 1: Keyword   (GIN record_domain_tsv_gin)
                    ├── Channel 2: Semantic  (HNSW record_emb_hnsw + iterative_scan)
                    ├── Channel 3: Fuzzy     (pg_trgm on knowledge.entity, 0010)
                    └── Channel 4: Graph     (AGE Cypher / WITH RECURSIVE, 0011)
                    │
                    ▼
               Reciprocal Rank Fusion (RRF, k = 60)
                    │
                    └── LEFT JOIN memory.learning_evidence (security_invoker view)
                    │
                    ▼
               Ranked memories + confidence counts + context_refs ──► Agent grounds in Enterprise Knowledge/Context Layer

[3. CONFIRM (feedback path)]
  Human verdict ──► INSERT into memory.outcome (append-only; UPDATE/DELETE blocked)
                    └──► memory.learning_evidence view reflects new counts immediately
```

---

## 3. Table-by-Table Column Glossary

### `memory.domain` (`0003_memory_domain.sql`)
Master list of business domains and hierarchy levels used to enforce multi-tenant isolation.

| Column | Type | Nullable / Default | Constraints / Indexes | Business Definition |
| --- | --- | --- | --- | --- |
| `domain_id` | `smallint` | NOT NULL | `PRIMARY KEY` | Compact 2-byte domain identifier (`0=org`, `1=payments`, `2=catalog`). Used across all domain-scoped tables and RLS checks. |
| `name` | `text` | NOT NULL | `UNIQUE` | Human-readable domain slug matching auth token claims (e.g., `'payments'`, `'catalog'`). |
| `scope_level` | `text` | NOT NULL, `'domain'` | `CHECK (IN ('org','domain'))` | Hierarchy grain. Extensible to `'team'` and `'user'` in enterprise without redesigning downstream tables. |
| `parent_id` | `smallint` | NULL | `FK -> memory.domain(domain_id)` | Parent scope in the hierarchy (`payments` and `catalog` roll up to `0=org`; `org` is `NULL`). |

---

### `memory.item` (`0004_memory_item_and_record.sql`, RLS in `0006`)
Permanent identity card for one logical memory (exactly one row per memory ever). Exists so `memory.outcome` and `knowledge.link` have real foreign keys regardless of how many versions exist in `memory.record`. **Forced RLS enabled.**

| Column | Type | Nullable / Default | Constraints / Indexes | Business Definition |
| --- | --- | --- | --- | --- |
| `memory_id` | `uuid` | NOT NULL, `uuidv7()` | `PRIMARY KEY` | Time-ordered PG18 UUIDv7 uniquely identifying one logical memory across all its versions. |
| `domain_id` | `smallint` | NOT NULL | `FK -> memory.domain`, part of `UNIQUE (memory_id, domain_id, kind)` | Business domain that owns this memory. |
| `kind` | `text` | NOT NULL | `CHECK (IN ('learning','episode'))`, part of `UNIQUE` | Whether this memory is a reusable `'learning'` or a single run `'episode'`. |
| `created_at` | `timestamptz` | NOT NULL, `now()` | — | UTC instant when this memory was first created. |

---

### `memory.record` (`0004`, RLS `0006`, text search `0008`, vector index `0009`)
Bitemporal version history for every learning and episode. Updates never overwrite in place — they close `recorded_period` on the old row and insert a new version. **Forced RLS enabled.**

| Column | Type | Nullable / Default | Constraints / Indexes | Business Definition |
| --- | --- | --- | --- | --- |
| `row_id` | `bigint` | NOT NULL, `IDENTITY` | `PRIMARY KEY` | Surrogate ID unique to one physical version row. |
| `memory_id` | `uuid` | NOT NULL | Composite `FK (memory_id, domain_id, kind) -> memory.item`; GiST `EXCLUDE` | Logical memory ID shared by all versions of the same memory. |
| `kind` | `text` | NOT NULL | `CHECK (IN ('learning','episode'))`, composite FK | `'learning'` (provisional lesson) or `'episode'` (one run). |
| `domain_id` | `smallint` | NOT NULL | `FK -> memory.domain`, composite FK, partial GIN `(domain_id, tsv)`, RLS | Business domain scoping RLS visibility and write permissions. |
| `status` | `text` | NOT NULL, `'active'` | `CHECK (IN ('active','retired','promoted'))` | Lifecycle state. `'promoted'` is set only after Phase 5 governance accepts a learning into the Enterprise Knowledge/Context Layer. |
| `body` | `text` | NOT NULL | Source for generated `tsv` | Standalone plain-English text of the learning or episode summary (no raw transcripts). |
| `content_hash` | `bytea` | NOT NULL | Partial `UNIQUE (domain_id, content_hash)` on current **learnings** (`record_current_learning_hash`, `0017`) | SHA-256 digest of normalized `body`; deduplicates reusable learnings within a domain. |
| `source_refs` | `text[]` | NOT NULL, `'{}'` | Partial `UNIQUE (domain_id, (source_refs[1]))` on current **episodes** (`record_current_episode_run`, `0017`) | Run IDs or conversation IDs (`source_refs[1]` uniquely identifies each episode/run so retries are idempotent while distinct runs stay distinct evidence). |
| `context_refs` | `text[]` | NOT NULL, `'{}'` | — | Authoritative Context Layer document/entity IDs this memory was grounded in (e.g., `doc@123`). |
| `promoted_ref` | `text` | NULL | — | Authoritative Context Layer reference assigned if/when promoted in Phase 5. |
| `valid_period` | `tstzrange` | NOT NULL | GiST `EXCLUDE (memory_id WITH =, valid_period WITH &&, recorded_period WITH &&)` | Half-open `[start, end)` window when this fact was **true in the real world**. |
| `recorded_period` | `tstzrange` | NOT NULL, `tstzrange(now(), NULL)` | GiST `EXCLUDE` | Half-open `[start, end)` window when **the database believed** this version (`lower()` = insert ts; `upper_inf()` = current). |
| `embedding` | `vector(768)` | NULL | Partial HNSW `record_emb_hnsw` (`vector_cosine_ops`, `m=16`, `ef_construction=64`) on current non-null rows | 768-dim semantic vector (`nomic-embed-text`, ADR-004) queried with `<=>` cosine distance. |
| `embedding_model` | `text` | NOT NULL | — | Model identifier that produced `embedding`; prevents silently mixing vectors from incompatible models. |
| `tsv` | `tsvector` | GENERATED `STORED` | Partial composite GIN `record_domain_tsv_gin (domain_id, tsv)` on current rows | Auto-stemmed English full-text vector (`to_tsvector('english', body)`) queried via `@@ websearch_to_tsquery(...)`. |

---

### `memory.outcome` (`0007_outcome_log.sql`)
Immutable, append-only ledger of human confirmations. **Forced RLS enabled.** `UPDATE`, `DELETE`, and `TRUNCATE` revoked from all app roles AND blocked by `BEFORE UPDATE OR DELETE` trigger `outcome_append_only`.

| Column | Type | Nullable / Default | Constraints / Indexes | Business Definition |
| --- | --- | --- | --- | --- |
| `outcome_id` | `bigint` | NOT NULL, `IDENTITY` | `PRIMARY KEY` | Unique sequential ID for each confirmation event. |
| `learning_id` | `uuid` | NOT NULL | Composite `FK (learning_id, domain_id, learning_kind) -> memory.item` (`0016`), B-tree index `outcome_learning_id_idx`, `UNIQUE (learning_id, episode_id)` | The learning whose confidence is affected (DB-enforced `kind='learning'` & same `domain_id`). |
| `episode_id` | `uuid` | NOT NULL | Composite `FK (episode_id, domain_id, episode_kind) -> memory.item` (`0016`), `UNIQUE (learning_id, episode_id)` | The specific run providing evidence (DB-enforced `kind='episode'` & same `domain_id`). |
| `learning_kind` / `episode_kind` | `text` | GENERATED `STORED` (`0016`) | Part of composite FKs above | Constant `'learning'` / `'episode'` columns enforcing kind integrity at the DB boundary without changing `INSERT`s. |
| `domain_id` | `smallint` | NOT NULL | `FK -> memory.domain`, RLS | Domain scoping this outcome. |
| `result` | `text` | NOT NULL | `CHECK (IN ('success','failure'))` | Human verdict for this run. |
| `confirmed_by` | `text` | NOT NULL | — | Identity of the engineer who confirmed or rejected the plan. |
| `confirmed_at` | `timestamptz` | NOT NULL, `now()` | — | UTC instant when the verdict was recorded. |

---

### `memory.learning_evidence` (`0007_outcome_log.sql` — View)
Aggregated confidence evidence per learning, created **`WITH (security_invoker = true)`** so it enforces the caller's RLS on `memory.outcome`.

| Column | Type | Business Definition |
| --- | --- | --- |
| `learning_id` | `uuid` | Logical ID of the learning (joined via `LEFT JOIN` onto `memory.record.memory_id`). |
| `successes` | `bigint` | Total confirmed `'success'` rows visible in the caller's domains. |
| `failures` | `bigint` | Total confirmed `'failure'` rows visible in the caller's domains. |
| `last_confirmed` | `timestamptz` | Most recent confirmation timestamp for this learning. |

---

### `agent_state.session_state` (`0005_agent_state.sql`, RLS in `0006`)
Short-lived per-session agent working scratchpad, isolated from durable learnings. **Forced RLS enabled.**

| Column | Type | Nullable / Default | Constraints / Indexes | Business Definition |
| --- | --- | --- | --- | --- |
| `session_id` | `uuid` | NOT NULL | **PG18 `PRIMARY KEY (session_id, valid_period WITHOUT OVERLAPS)`** | Unique identifier for one agent session. |
| `domain_id` | `smallint` | NOT NULL | `FK -> memory.domain`, RLS | Business domain of the session. |
| `state` | `jsonb` | NOT NULL, `'{}'` | — | Flexible JSON working state for the active session. |
| `valid_period` | `tstzrange` | NOT NULL | Part of PG18 temporal PK (`WITHOUT OVERLAPS`) | Time window when this state snapshot was active; Postgres rejects overlapping windows for the same session. |
| `updated_at` | `timestamptz` | NOT NULL, `now()` | — | Last write timestamp. |

---

### `knowledge.entity` (`0010_knowledge.sql`)
Domain-scoped entities (people, systems, processes, terms, docs) mentioned by memories. Relational source of truth projected into Apache AGE. **Forced RLS enabled.**

| Column | Type | Nullable / Default | Constraints / Indexes | Business Definition |
| --- | --- | --- | --- | --- |
| `entity_id` | `uuid` | NOT NULL, `uuidv7()` | `PRIMARY KEY`, `UNIQUE (entity_id, domain_id)` | PG18 time-ordered UUIDv7 uniquely identifying one entity. |
| `domain_id` | `smallint` | NOT NULL | `FK -> memory.domain`, part of `UNIQUE (domain_id, entity_type, name)`, RLS | Owning business domain scoping RLS and same-domain edge FKs. |
| `entity_type` | `text` | NOT NULL | `CHECK (IN ('person','system','process','term','doc'))` | Entity category. |
| `name` | `text` | NOT NULL | GIN trigram index `entity_name_trgm_gin (name gin_trgm_ops)` | Canonical entity name; indexed with `pg_trgm` for typo-tolerant fuzzy search (Channel #3). |
| `aliases` | `text[]` | NOT NULL, `'{}'` | — | Short alternate names/abbreviations (e.g., `ARRAY['CAB', 'Change Board']`). |
| `context_id` | `text` | NULL | — | Authoritative Context Layer entity/document ID when one exists. |
| `created_at` | `timestamptz` | NOT NULL, `now()` | — | UTC timestamp when this entity was first created. |

---

### `knowledge.link` (`0010_knowledge.sql`)
Typed bitemporal edges connecting entities to memories or other entities within **one** domain (composite FKs prevent cross-domain links). Relational source of truth for `WITH RECURSIVE` fallback and Apache AGE projection. **Forced RLS enabled.**

| Column | Type | Nullable / Default | Constraints / Indexes | Business Definition |
| --- | --- | --- | --- | --- |
| `link_id` | `bigint` | NOT NULL, `IDENTITY` | `PRIMARY KEY` | Sequential ID for each edge row. |
| `domain_id` | `smallint` | NOT NULL | `FK -> memory.domain`, composite FKs to `knowledge.entity`, RLS | Domain scoping RLS and guaranteeing both endpoints belong to the same domain. |
| `memory_id` | `uuid` | NULL | Composite `FK (memory_id, domain_id) -> memory.item` (`0016`), partial index `link_memory_id_idx` | Linked memory in the **same domain** when connecting an entity to a learning/episode (`CHECK` requires `memory_id` or `dst_entity_id`). |
| `src_entity_id` | `uuid` | NOT NULL | Composite `FK (src_entity_id, domain_id) -> knowledge.entity`, partial index `link_domain_src_idx` | Source entity of the edge. |
| `dst_entity_id` | `uuid` | NULL | Composite `FK (dst_entity_id, domain_id) -> knowledge.entity`, partial index `link_domain_dst_idx` | Target entity for entity-to-entity hops. |
| `relation` | `text` | NOT NULL | — | Typed edge label (e.g., `'mentions'`, `'grounded_in'`, `'uses'`, `'depends_on'`, `'documented_in'`). |
| `valid_period` | `tstzrange` | NOT NULL, `tstzrange(now(), NULL)` | Partial indexes on `upper_inf` | World-time window when this relationship held. |
| `recorded_period` | `tstzrange` | NOT NULL, `tstzrange(now(), NULL)` | Partial indexes on `upper_inf` | System-time window when the database held this link. |

---

### Apache AGE Graph Projection (`seahorse` schema — `0011_age_graph.sql`)
Rebuildable property-graph projection created by `ag_catalog.create_graph('seahorse')`, backed by regular Postgres tables inside schema `seahorse`. Rebuilt anytime from relational `knowledge.entity`, `knowledge.link`, and `memory.item` via `knowledge.rebuild_age_graph()`.

| Object | Kind | Backing Source | Purpose |
| --- | --- | --- | --- |
| `seahorse."Entity"` | Vertex label | `knowledge.entity` | Node carrying `{entity_id, domain_id, entity_type, name}` |
| `seahorse."Memory"` | Vertex label | `memory.item` (linked) | Node carrying `{memory_id, domain_id, kind}` |
| `seahorse."RELATES_TO"` | Edge label | `knowledge.link` (`dst_entity_id IS NOT NULL`) | Entity-to-entity hop carrying `{domain_id, relation}` |
| `seahorse."MENTIONS"` | Edge label | `knowledge.link` (`memory_id IS NOT NULL`) | Memory-to-entity edge carrying `{domain_id, relation}` |
| `seahorse."NEXT"` | Edge label | Future consolidation / version chains | Optional sequence/near-repeat edge |
| `knowledge.rebuild_age_graph()` | Function | Admin-only (`0016`) | Global rebuild of the entire AGE projection (revoked from `seahorse_worker`) |
| `knowledge.rebuild_age_graph_for_domain(smallint)` | Function | `seahorse_worker` (`0016`) | Domain-scoped rebuild: deletes & rebuilds ONLY `p_domain_id` vertices/edges |
| `knowledge.age_domain_id(agtype)` | Function | `IMMUTABLE` (`0016`) | Extracts `domain_id` from AGE `properties` for **Forced RLS on all 7 AGE backing tables** |

*(Security rule: every openCypher query joins returned `memory_id`s back to `memory.record` so Forced RLS and current-row bitemporal filters always apply.)*

---

### `ops.retain_job` (`0012_ops_and_recall_log.sql`)
Async retain job queue polled by `seahorse-worker` using `FOR UPDATE SKIP LOCKED`. **Forced RLS enabled** so `GET /v1/jobs/{job_id}` never leaks across domains.

| Column | Type | Nullable / Default | Constraints / Indexes | Business Definition |
| --- | --- | --- | --- | --- |
| `job_id` | `uuid` | NOT NULL, `uuidv7()` | `PRIMARY KEY` | Returned immediately by `POST /v1/retain` (`202 Accepted`). |
| `domain_id` | `smallint` | NOT NULL | `FK -> memory.domain`, RLS | Owning domain scoping job visibility. |
| `status` | `text` | NOT NULL, `'queued'` | `CHECK (IN ('queued','running','done','failed'))`, partial index `retain_job_queued_idx` | Job lifecycle state (aligned with `04-api-contract.md`); partial index keeps `SKIP LOCKED` claims fast. |
| `payload` | `jsonb` | NOT NULL | — | Retain request body processed asynchronously by the worker. |
| `result` | `jsonb` | NULL | — | Created `memory_id`s / summary on success. |
| `error` | `text` | NULL | — | Error or quality-gate rejection details on failure. |
| `attempts` | `smallint` | NOT NULL, `0` | — | Worker claim attempt counter for retry handling. |
| `created_at` / `updated_at` | `timestamptz` | NOT NULL, `now()` | `retain_job_queued_idx (created_at)` | Queueing and last-update timestamps. |

---

### `ops.outbox` (`0012_ops_and_recall_log.sql`)
Transactional outbox (FR-12). Every memory write (`retain`, `change`, `confirm`) inserts one row here in the **exact same transaction** so downstream subscribers never miss or double-read events.

| Column | Type | Nullable / Default | Constraints / Indexes | Business Definition |
| --- | --- | --- | --- | --- |
| `event_id` | `bigint` | NOT NULL, `IDENTITY` | `PRIMARY KEY`, partial index `outbox_unpublished_idx` | Monotonic ID for ordering and idempotent consumer deduplication. |
| `aggregate_id` | `uuid` | NOT NULL | — | Logical `memory_id` (or `learning_id`) affected. |
| `event_type` | `text` | NOT NULL | — | Event name (`'memory.retained'`, `'memory.changed'`, `'outcome.recorded'`). |
| `payload` | `jsonb` | NOT NULL | — | JSONB event body for downstream subscribers. |
| `created_at` | `timestamptz` | NOT NULL, `now()` | — | When the transaction committed the event. |
| `published_at` | `timestamptz` | NULL | Partial index `WHERE published_at IS NULL` | `NULL` until forwarded to downstream bus; keeps publisher scans O(pending). |

---

### `recall_log.lookup` (`0012_ops_and_recall_log.sql`)
Privacy-safe recall audit log (FR-13). **Forced RLS enabled.** Stores query SHA-256 fingerprint — **never raw question text** unless governance approves.

| Column | Type | Nullable / Default | Constraints / Indexes | Business Definition |
| --- | --- | --- | --- | --- |
| `lookup_id` | `uuid` | NOT NULL, `uuidv7()` | `PRIMARY KEY` | Returned in `POST /v1/recall` so callers can submit feedback later. |
| `domain_id` | `smallint` | NOT NULL | `FK -> memory.domain`, index `(domain_id, created_at DESC)`, RLS | Domain scoping audit visibility. |
| `caller` | `text` | NOT NULL | — | Authenticated caller identity from token. |
| `query_fingerprint` | `bytea` | NOT NULL | — | SHA-256 hash of normalized question (privacy-safe). |
| `result_memory_ids` | `uuid[]` | NOT NULL, `'{}'` | — | Ordered list of `memory_id`s returned to the agent. |
| `channels` | `text[]` | NOT NULL, `'{}'` | — | Search channels that ran (`semantic`, `keyword`, `fuzzy_name`, `graph`). |
| `latency_ms` | `integer` | NULL | — | Recall duration in milliseconds (supports NFR-6 p50/p95 benchmarks). |
| `feedback` | `text` | NULL | `CHECK (NULL or 'helpful'/'unhelpful')` | Optional caller feedback on recall quality. |
| `created_at` | `timestamptz` | NOT NULL, `now()` | Index `(domain_id, created_at DESC)` | UTC timestamp of the lookup. |

---

### `ops.retain_gate_result` (`0012_ops_and_recall_log.sql`, RLS in `0016`)
Quality-gate verdict log (FR-15). **Forced RLS enabled** (`0016`, revoked from `seahorse_api`). Stores `candidate_hash` only — **never copies rejected text** into a second table.

| Column | Type | Nullable / Default | Constraints / Indexes | Business Definition |
| --- | --- | --- | --- | --- |
| `gate_id` | `bigint` | NOT NULL, `IDENTITY` | `PRIMARY KEY` | Sequential verdict ID. |
| `candidate_hash` | `bytea` | NOT NULL | — | SHA-256 hash of candidate text (replay from `source_ref` to debug). |
| `domain_id` | `smallint` | NOT NULL | `FK -> memory.domain`, index `(domain_id, verdict, created_at DESC)` | Domain of the candidate. |
| `kind` | `text` | NOT NULL | `CHECK (IN ('learning','episode'))` | Candidate memory kind. |
| `round` | `smallint` | NOT NULL, `1` | — | Gate round (bounded at max 2 judge rounds). |
| `stage` | `text` | NOT NULL | `CHECK (IN ('deterministic','judge'))` | Deterministic rule check vs stateless LLM judge (Phase 3). |
| `verdict` | `text` | NOT NULL | `CHECK (IN ('pass','rewrite','reject'))` | Gate outcome. |
| `reasons` / `undefined_terms` | `text[]` | NOT NULL, `'{}'` | — | Machine-readable rejection reasons & undefined terms (improves extraction prompts). |
| `judge_model` / `prompt_version` | `text` | NULL | — | Model & prompt version used by the judge (for auditability). |
| `memory_id` | `uuid` | NULL | `FK -> memory.item(memory_id)` | Set only when the candidate passed and was written. |
| `created_at` | `timestamptz` | NOT NULL, `now()` | Index `(domain_id, verdict, created_at DESC)` | UTC timestamp of the verdict. |

---

### Operational / Audit / Scheduled Jobs (`0013_audit_and_jobs.sql` & `public`)
- **`seahorse_auditor`** (`NOLOGIN` role, `0013`): `pgaudit.role = 'seahorse_auditor'` logs `AUDIT: OBJECT` for every `INSERT`, `UPDATE`, and `DELETE` on `memory.record`, `memory.item`, and `memory.outcome` (plus session-level `ddl, role`).
- **`ops.run_retention(older_than interval DEFAULT interval '90 days')`** (`0013`): hard-deletes only closed historical `memory.record` rows (`NOT upper_inf(recorded_period)`); scheduled daily at `0 3 * * *` via `pg_cron` job `seahorse-retention` in `cron.job`.
- **`public.schema_migrations`** (`scripts/migrate.sh`): `filename text PK`, `applied_at timestamptz` — tracks applied migrations atomically inside each migration's `--single-transaction`.
- **`public.bootstrap_marker`** (`container/initdb/00_bootstrap.sql`): `bootstrapped_at timestamptz`, `note text` — proves first-boot `initdb` ran once on a fresh volume.

---

## 4. Complete SQL Query Catalog (`db/queries/` — All 13 Ready for Rust `include_str!`)

Every file holds **strictly one SQL statement** using `$1, $2, ...` bind parameters so the Phase 2 Rust API loads them unchanged:

| File | Operation | Key Postgres Features Used |
| --- | --- | --- |
| `retain_run.sql` | Atomic idempotent retain | Data-modifying CTEs, partial `ON CONFLICT`, `memory.outcome`, `ops.outbox` |
| `change_memory.sql` | Bitemporal version update | Close `recorded_period`, **PG18 `RETURNING OLD/NEW`**, `ops.outbox` |
| `confirm_run.sql` | Human verdict confirmation | RLS visibility check, append-only `memory.outcome`, `ops.outbox` |
| `learning_evidence.sql` | Batch confidence lookup | `memory.learning_evidence` (`security_invoker`), `ANY ($1::uuid[])` |
| `learning_history.sql` | Full version timeline | `lower()`/`upper()`, `upper_inf()` → SQL `NULL` for JSON |
| `recall_as_of_valid.sql` | World-time time-travel | `valid_period @> $1 AND recorded_period @> now()` |
| `recall_as_of_recorded.sql` | Audit time-travel | `valid_period @> $1 AND recorded_period @> $2` |
| `recall_keyword.sql` | Channel #1: Keyword | `websearch_to_tsquery`, `tsv @@ q`, `ts_rank_cd`, GIN `record_domain_tsv_gin` |
| `recall_semantic.sql` | Channel #2: Semantic | `embedding <=> $1::vector(768)`, partial HNSW + `hnsw.iterative_scan` |
| `recall_fuzzy.sql` | Channel #3: Fuzzy Name | `pg_trgm` `%` + `similarity()`, GIN `entity_name_trgm_gin` |
| `recall_graph_sql.sql` | Channel #4a: Graph (SQL) | `WITH RECURSIVE ... CYCLE` 0..3 hops over `knowledge.link` |
| `recall_graph_cypher.sql` | Channel #4b: Graph (AGE) | `ag_catalog.cypher(..., $1)` bound `agtype` 0..3 hops + RLS join |
| `recall_fused.sql` | Hybrid Recall (RRF) | Reciprocal Rank Fusion (`1 / (60 + rank)`), `found_by[]`, `LEFT JOIN` evidence |
