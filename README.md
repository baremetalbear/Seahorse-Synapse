# Seahorse POC

Seahorse is the memory layer for our AI agents: it keeps what agents learn by doing the work, in one **PostgreSQL 18.7** database (with **pgvector 1.0.0**, **Apache AGE 1.8.0**, `pg_trgm`, `btree_gist`, `btree_gin`, `pgaudit`, `pg_cron`), behind a **Rust Memory API** (`api/`) that agents call over HTTP or MCP. Build **PostgreSQL first** (pure SQL + SQL tests, no Python), then **Rust** (with local Ollama/Kimi models for real embeddings and extraction).

> **Start here:** For a hands-on, step-by-step build walkthrough with starter snippets and checks, read [`docs/00-developer-guide.md`](docs/00-developer-guide.md).

## What we are trying to do

**The idea.** An agent helping an engineer recalls memory first, grounds itself in the Enterprise Knowledge/Context Layer, asks the engineer to confirm its plan, and then retains the experience. The next engineer who asks something similar gets that lesson back first, with how often it has held up.

**Memory versus knowledge.** What the enterprise knows, its ontology and knowledge graph, stays in the Enterprise Knowledge/Context Layer, which is the authority. Seahorse holds only what agents learn, and memory never overrides the Enterprise Knowledge/Context Layer. Two kinds of memory share one table:

| Kind | What it is | How agents treat it |
| --- | --- | --- |
| Learning | A reusable lesson, with the Context Layer doc it was grounded in | Provisional. Its confidence is computed from confirmed outcomes |
| Episode | One run: the task, the Context Layer doc used, the outcome, who confirmed it | History, and evidence for a learning |

Each confirmed success or failure is one row in an append-only outcome log. A learning that keeps holding up can later be promoted into the Enterprise Knowledge/Context Layer through the Enterprise Evaluation & Governance Layer; that is phase 5 and is designed later.

**Three operations.** Retain saves a run and its lesson once, in one transaction. Recall runs up to four ranked searches (meaning, words, fuzzy name, graph), merges them by reciprocal rank fusion, and returns each memory with its confidence and Context Layer references. Confirm appends the engineer's verdict, which moves confidence up or down.

**Why PostgreSQL.** We could not adopt Hindsight: its container image failed the Nexus vulnerability scan, and it requires PostgreSQL regardless. PostgreSQL 18.7 with `pgvector` 1.0.0, `age` 1.8.0, `pg_trgm`, `btree_gist`, and `pgaudit` covers vectors, text search, multi-hop graph, bitemporal history, and domain RLS in one transactional store. `pgvectorscale` is dropped (moved to maintenance mode upstream in October 2026, and absent from Azure's PG 18 list); HNSW is the baseline on both, and Azure's `pg_diskann` remains a production-only index swap if scale requires it (`notes/decisions/ADR-002`).

**Why a Rust API.** The Memory API is the only way agents reach the database. It enforces the caller's domains (row-level security does it again inside PostgreSQL), loads the SQL files from `db/queries/` unchanged, and exposes the same operations twice: HTTP first, then MCP tools.

![End-to-end architecture](docs/diagrams/architecture.svg)

**Phases.** Database: 0 environment and extensions; 1 retain and recall by meaning and words, with confidence; 2 fuzzy name, graph and as-of questions; 3 extraction from conversations; 4 consolidation (optional); 5 promotion (designed later). API: 1 service shell; 2 recall; 3 retain, jobs and outcomes; 4 auth, tracing and limits; 5 history; 6 MCP over stdio; 7 MCP over Streamable HTTP.

**Still open.** The decisions not yet made are listed, with proposed owners, in the requirements (open questions 1 to 13) and the API contract (open decisions). The largest: which DiskANN path for Azure, which embedding model, and how confidence is scored.

## What is in this folder

| Path | What it is |
| --- | --- |
| `docs/00-developer-guide.md` | **Hands-on step-by-step build guide** (Postgres first → Rust second) with starter snippets, TODOs, checks, and watch-outs |
| `docs/01-extension-request.md` | The approval request: what the store does and why each PostgreSQL extension is needed |
| `docs/02-requirements.md` | Phases, requirements, platform versions, acceptance criteria, open questions |
| `docs/03-design.md` | How it works inside PostgreSQL: schema, retain, recall, confirm, evaluation, time, security, path to Azure |
| `docs/04-api-contract.md` | The Rust Memory API: endpoints, errors, MCP tools, database usage, embedder |
| `docs/05-learning-guide-postgres.md` | Deep-dive PostgreSQL syllabus (M0 to M16, M8 dropped) |
| `docs/06-learning-guide-rust-api.md` | Deep-dive Rust Memory API syllabus (R0 to R15) |
| `docs/07-learning-path-and-tutor.md` | Combined Postgres → Rust order and skeleton map |
| `docs/diagrams/` | PNG and SVG diagrams; `architecture.excalidraw` is editable at excalidraw.com |
| `db/`, `container/`, `scripts/`, `api/` | Project skeleton: migrations (`migrations_todo/` → `migrations/`), 1-query-per-file `queries/`, SQL `tests/`, container, Rust workspace (no Python) |
| `data/` | Synthetic sample data only |
| `AGENTS.md`, `CLAUDE.md`, `TUTOR_PROMPTS.md` | Rules and prompts for the AI tutor (single source of truth) |
| `PROGRESS.md`, `notes/` | Your progress log, module notes and decision records |

## Reading order

1. This README.
2. `docs/00-developer-guide.md`: the step-by-step build walkthrough (start here to build).
3. `docs/01-extension-request.md`, `docs/02-requirements.md`, `docs/03-design.md`, `docs/04-api-contract.md`: design & contract reference.
4. `docs/07-learning-path-and-tutor.md`, `05`, `06`: deeper study modules and SME checklists.

## How to start

You need Podman or Docker, `psql` (or container `psql`), Rust 1.94 or newer (Phase 2), Ollama (for local embeddings/LLM in Phase 2), and an AI coding agent.

1. Copy `.env.example` to `.env`.
2. Start Phase 1 in `docs/00-developer-guide.md` (PostgreSQL 18.7 + extensions + SQL tests). Move each migration template from `db/migrations_todo/` into `db/migrations/` only when you write it.
3. Start your agent in this folder (`AGENTS.md` / `CLAUDE.md`) and paste prompt 2 from `TUTOR_PROMPTS.md`.
4. Once Phase 1 SQL tests pass, run `make api-check` and start Phase 2 (Rust Memory API).

## Rules

- Synthetic data only. Never load real customer, production, or regulated data, in any phase, unless data governance approves it in writing (requirements, NFR-5).
- Write every learning file yourself. The tutor gives hints, not answers.
- Record every decision in `notes/decisions/`.
