# Seahorse PostgreSQL POC: Requirements

Last reviewed 2026-12-02.

## Purpose and decision requested

We are asking for a go-ahead to run a PostgreSQL 18 proof of concept (POC) for Seahorse, an agent memory store that keeps what agents learn by doing the work: episodes (what happened on each run) and learnings (reusable lessons held with a confidence level), in one database. Authoritative knowledge stays in the Enterprise Knowledge/Context Layer.

- **Why now:** we could not adopt Hindsight. Its container image failed the Nexus vulnerability scan, and several rebuilds did not fix it. The platform team is already setting up pgvectorscale and Apache AGE.
- **Where it runs:** the POC runs in a Docker image we build and scan. The target for production is Azure Database for PostgreSQL flexible server.
- **What we need from the team:**
    1. Approval to run the POC in phases, with a demo at each gate.
    2. Agreement on the extension list in the Platform requirements section.
    3. An owner for each item under Open questions.
- **Companion documents:** the [design document](03-design.md) covers how PostgreSQL stores and retrieves memory, and why each extension is needed. The Memory API that agents call, over HTTP and MCP, is specified in the [API contract](04-api-contract.md). The gateway in front of the API is out of scope.

## Scope, non-goals and phases

The POC runs in phases 0 to 4; phase 5 is designed later. Each phase ends with a demo, and the next phase starts only after its gate passes.

| Phase | Delivers | Gate to pass |
| --- | --- | --- |
| 0. Environment | Docker image with PostgreSQL 18 and every extension; schemas, roles and row-level security created | Image passes the Nexus scan; `CREATE EXTENSION` succeeds for each extension |
| 1. Retain and recall | Episodes and learnings retained through the API, with embeddings and Context Layer references; vector and keyword search, filtered by domain; outcome log and computed confidence | Recall measured on the evaluation case set and compared with exact (non-index) search; confidence moves up and down with recorded outcomes |
| 2. Graph and time | Entities and links in a graph; valid-time and record-time history on every record | "As of" queries and multi-hop graph queries return correct results on test cases |
| 3. Conversation memory | LLM extracts an episode and its learnings from each conversation, passes them through the quality gate, and links near-repeats | Reviewers accept a sample of extracted episodes and learnings against a written rubric |
| 4. Consolidation (optional) | Merge near-repeat learnings, summarize old episodes, and flag learnings ready to promote | Agreed after phase 3 |
| 5. Promotion (later) | Proven learnings handed to the Enterprise Evaluation & Governance Layer and, if accepted, to the Enterprise Knowledge/Context Layer; the store marks them promoted with the Context Layer reference | Designed with the Enterprise Governance Layer and Enterprise Knowledge/Context Layer teams after phase 3 |

**In scope:** the PostgreSQL schema, extensions, indexes, retrieval queries, write and extraction pipeline, security model, and the POC image.

**Non-goals:**

- The gateway in front of the Memory API, and the mechanics of promotion into the Enterprise Knowledge/Context Layer (phase 5). The Memory API and its MCP tools are specified separately in the [API contract](04-api-contract.md)
- A user interface for confirming runs or approving promotion
- Changes to the Enterprise Knowledge/Context Layer
- Model training or fine-tuning
- Production high availability, disaster recovery and sizing. These come after the POC, on Azure.

## Memory model

Seahorse keeps what agents learn, scoped by domain, not by user. Per-user scoping was ruled out because it multiplies storage. What the enterprise knows, its ontology and knowledge graph, stays in the Enterprise Knowledge/Context Layer; memory never overrides it.

| Kind | What it holds | Where it comes from | Trust |
| --- | --- | --- | --- |
| Learning | A reusable lesson from doing the work, such as which Context Layer doc to follow for a task, with its Context Layer references | Retained after a confirmed run; extracted from conversations from phase 3 | Provisional. Its confidence is computed from confirmed successes and failures |
| Episode | One run: the task, the Context Layer doc it was grounded in, the outcome and who confirmed it | Retained after each run; extracted from conversations from phase 3 | Never authoritative. It is the history of what happened and the evidence for a learning |

- Each confirmed success or failure is one row in an append-only outcome log. A learning's confidence is computed from those rows; the scoring rule is an open question.
- A learning that keeps holding up can be promoted into the Enterprise Knowledge/Context Layer through the Enterprise Evaluation & Governance Layer. That is phase 5 and is designed later.
- An episode stores key points, not the transcript. Whether transcripts are kept at all, and for how long, is an open question.
- These definitions follow the architecture team's memory versus knowledge model and need the team's confirmation.

## Functional requirements

| ID | Requirement | Phase |
| --- | --- | --- |
| FR-1 | Store learnings and episodes, each with a domain, Context Layer references, a source reference and a status | 1 |
| FR-2 | Store an embedding with each record, produced by one approved model at one fixed dimension, with the model's ID | 1 |
| FR-3 | Make writes idempotent: the same content in the same domain is stored once, detected by a content hash. A repeat adds its new source to the existing record | 1 |
| FR-4 | Keep history: an update closes the current version and inserts a new one. Hard deletes happen only for retention and deletion requests, and each one is audited | 2 |
| FR-5 | Record each confirmed success or failure of a learning in an append-only outcome log (who confirmed, when, which episode), and compute the learning's confidence from it | 1 |
| FR-6 | Semantic search over embeddings, filtered by domain, kind and status | 1 |
| FR-7 | Keyword search over record text, and fuzzy matching on entity names and identifiers | 1 (keyword), 2 (fuzzy names) |
| FR-8 | Time queries: what was true at a given time, and what we knew at a given time | 2 |
| FR-9 | Graph queries: start from matched entities and follow links for a bounded number of hops | 2 |
| FR-10 | Combine the ranked searches (meaning, keyword, fuzzy name, graph) into one list by reciprocal rank fusion, apply time as a filter, and return each result with its confidence and the searches that found it | 1 (meaning and keyword), 2 (fuzzy name, graph and as-of) |
| FR-11 | Extract an episode and its learnings from a conversation, link them to entities, and link near-repeats instead of merging them | 3 |
| FR-12 | Record every memory change in an outbox table in the same transaction, so other systems can follow changes | 1 |
| FR-13 | Log each lookup (query fingerprint, results returned, feedback) for evaluation. Question text is stored only if governance approves | 1 |
| FR-14 | Run scheduled maintenance inside the database: retention, cleanup and index upkeep | 2 |
| FR-15 | Retain-time quality gate: write a candidate memory only if it passes deterministic checks and, from phase 3, a stateless judge that sees only the candidate text and confirms it is understandable without the source conversation. Record every verdict without storing the rejected text | 1 (deterministic checks), 3 (judge) |
| FR-16 | Recall evaluation: a synthetic, hand-written case set run in a retrieval test (recall@k, reciprocal rank) and a fresh-agent test in three modes (none, recalled, oracle). Results are stored per run with the git commit and configuration, and a change must not fall below the stored baseline | 1 (retrieval test), 3 (fresh-agent test) |
| FR-17 | Mark a learning as promoted and store its Context Layer reference once governance and the Enterprise Knowledge/Context Layer accept it. The transfer itself is designed later | 5 |

## Non-functional requirements

The POC sets no performance numbers in advance. It measures them, and the team agrees the targets before production.

| ID | Area | Requirement | How it is checked |
| --- | --- | --- | --- |
| NFR-1 | Access | Separate roles for migration, the API, the worker and read-only use. No application connects as the table owner or a superuser | Role and grant review |
| NFR-2 | Isolation | Row-level security on every memory table, so a session sees only its permitted domains | Tests show cross-domain reads return no rows |
| NFR-3 | Authentication | TLS on every connection. Passwords use SCRAM-SHA-256, since PostgreSQL 18 deprecates md5. On Azure, use Microsoft Entra ID where the platform team allows | Server configuration review |
| NFR-4 | Audit | Writes, deletes and role changes are audit-logged with pgAudit | Sample audit log reviewed |
| NFR-5 | Privacy | POC data is synthetic or public. No regulated/PII data unless data governance approves it in writing | Data source sign-off |
| NFR-6 | Performance | Report p50 and p95 recall latency, and recall@k of each index against exact search, at the POC data size | Benchmark report at each gate |
| NFR-7 | Portability | Everything in the POC either runs on Azure flexible server or is marked POC-only, with its Azure substitute named | Portability table in the design document |
| NFR-8 | Supply chain | Extensions are built from pinned release tags. The final image carries no build tools | Nexus scan report |
| NFR-9 | Change control | Schema changes ship as versioned migrations, applied by the migration role only | Migration history |
| NFR-10 | Observability | Query statistics through `pg_stat_statements`; slow queries checked with `EXPLAIN (ANALYZE, BUFFERS)` | Gate demo |

## Platform requirements

The POC runs PostgreSQL 18, pinned to 18.7, the minor version Azure uses for new servers. Every extension in the list is on Azure's PostgreSQL 18 list, so the POC versions match Azure's wherever an upstream release exists. Where Azure lists a version newer than the latest upstream release, the POC uses the latest upstream release and the gap is noted in the table.

| Extension | POC image | Azure flexible server, PG 18 | Preload needed on Azure | Used from phase |
| --- | --- | --- | --- | --- |
| `vector` (pgvector) | 1.0.0 (verified installed from `trixie-pgdg`; defaults `hnsw.iterative_scan` to `strict_order`) | 0.8.7 | No | 1 |
| `vectorscale` (pgvectorscale) | **Dropped.** See the note below | **Not listed** | n/a | — |
| `pg_diskann` | Not available. It ships only on Azure | 0.6.6 | No | Production only, if volume demands it |
| `age` (Apache AGE) | 1.8.0 for PG 18, the latest upstream release. Azure's 1.8.1 is not on the upstream releases page | 1.8.1 | Yes | 2 |
| `pg_trgm` | Ships with PostgreSQL | 1.6 | No | 2 |
| `btree_gin` | Ships with PostgreSQL | 1.3 | No | 1 |
| `btree_gist` | Ships with PostgreSQL | 1.8 | No | 1 |
| `pg_cron` | 1.6.6 or later. PG 18 support was added in 1.6.6 | 1.6 | Yes | 2 |
| `pgaudit` | 18.0, to match Azure. 18.1 adds bug fixes | 18.0 | Yes | 0 |
| `pg_stat_statements` | Ships with PostgreSQL | 1.12, preloaded | Already preloaded; must be allowlisted and created | 0 |

Sources: [Azure extension versions](https://learn.microsoft.com/en-us/azure/postgresql/extensions/concepts-extensions-versions), [Azure supported versions](https://learn.microsoft.com/en-us/azure/postgresql/configure-maintain/concepts-supported-versions), [pgvectorscale releases](https://github.com/timescale/pgvectorscale/releases), [Apache AGE Docker tags](https://hub.docker.com/r/apache/age/tags), [PostgreSQL 18 on Azure, GA](https://techcommunity.microsoft.com/blog/adforpostgresql/-/4469802), [pgvector changelog](https://github.com/pgvector/pgvector/blob/master/CHANGELOG.md), [pg_cron releases](https://github.com/citusdata/pg_cron/releases), [pgAudit releases](https://github.com/pgaudit/pgaudit/releases). Checked 2026-11-18; Azure versions rechecked 2026-11-20.

**pgvectorscale is dropped (decided; see `notes/decisions/ADR-002`).** The platform team originally planned pgvectorscale from day one. Two facts closed the question:

1. In October 2026 Tiger Data (Timescale) moved pgvectorscale to **maintenance mode**, directing new vector-search work to a separate alpha extension, `pg_vectorsearch` ([Tiger Data, 13 October 2026](https://www.tigerdata.com/blog)). PostgreSQL 18 support did land upstream ([PR #254](https://github.com/timescale/pgvectorscale/pull/254)), so availability was never the blocker.
2. It is not on Azure Flexible Server's PostgreSQL 18 extension list, and Azure's own DiskANN extension, `pg_diskann`, does not run outside Azure.

Together these mean the POC would tune an index it can never ship. The decision is **option 3**: pgvector HNSW is the baseline in the POC and on Azure, and `pg_diskann` stays a production-only index swap if data volume ever demands it. The swap touches one `CREATE INDEX` statement: the column, the `<=>` cosine operator and every query stay the same.

**Other platform requirements:**

- Docker or Podman to build and run the POC image, and a Nexus path to scan it
- An approved embedding model. Its dimension decides the index: pgvector HNSW indexes up to 2,000 dimensions for `vector` and 4,000 for `halfvec` ([pgvector](https://github.com/pgvector/pgvector)), and `pg_diskann` up to 16,000 ([Azure docs](https://learn.microsoft.com/en-us/azure/postgresql/extensions/how-to-use-pgdiskann))
- An approved LLM endpoint for extraction, needed from phase 3
- On Azure, `azure.extensions` must allowlist each extension, and `shared_preload_libraries` must include `age`, `pg_cron` and `pgaudit`, which needs a server restart

## Acceptance criteria

A phase passes when every box under it is ticked and the result is shown at the gate demo.

**Phase 0: Environment**

- [ ] The image builds from pinned tags, and the final image contains no compilers or build toolchains
- [ ] The Nexus scan passes, or every finding has a written disposition
- [ ] Each extension in the platform table installs, and `SELECT extname, extversion FROM pg_extension` matches the table
- [ ] The roles exist, and a test proves the application roles cannot bypass row-level security

**Phase 1: Retain and recall**

- [ ] At least one domain of synthetic episodes and learnings is loaded, with embeddings and Context Layer references
- [ ] The evaluation case set and the scoring rule are agreed before results are seen
- [ ] Recall@k and p50 and p95 latency are reported for HNSW and for exact (non-index) search
- [ ] Keyword search returns the expected records on the test cases
- [ ] Combined results show which searches found each record, with its confidence
- [ ] Every write produces exactly one outbox row
- [ ] The deterministic gate rejects a candidate with relative time words and no absolute date, records the reason, and does not store the rejected text
- [ ] The retrieval test reports recall@k and reciprocal rank per case category, stored with the git commit and configuration
- [ ] Recording a success raises a learning's confidence and recording a failure lowers it, and outcome rows are never updated

**Phase 2: Graph and time**

- [ ] Entities and links load into the AGE graph, a two-hop Cypher query returns the expected paths, and fuzzy-name search finds misspelled entity names
- [ ] An update closes the old version, and the database rejects overlapping versions
- [ ] "As of" queries return the version that was true at that time, and the version that was known at that time
- [ ] A scheduled retention job runs through pg_cron and is audit-logged

**Phase 3: Conversation memory**

- [ ] Extraction turns each sample conversation into one episode and its learnings
- [ ] Near-repeat learnings in a domain are linked, not merged
- [ ] Reviewers score a sample of extracted learnings against a written rubric, and the pass mark is agreed beforehand
- [ ] Each extracted learning carries the Context Layer references of the run it came from
- [ ] The stateless judge passes or rewrites each candidate, and a candidate that has not passed after two rounds is not written
- [ ] The fresh-agent test reports pass rate in none, recalled and oracle modes, and the same cases run against a store built with the gate and one built without it

## Open questions

Owners are listed by role until the team names people.

| # | Question | Proposed owner | Needed before |
| --- | --- | --- | --- |
| 1 | ~~pgvectorscale is not on Azure's list. Which option do we take?~~ **Closed 2026-12-12: option 3, HNSW everywhere. See `notes/decisions/ADR-002`.** | Platform team | Phase 1 |
| 2 | Who owns the POC image and the Azure server, and who patches them? | Platform team | Phase 0 |
| 3 | Which embedding model is approved, and at what dimension? The POC runs `nomic-embed-text` at 768 locally (`notes/decisions/ADR-004`); an enterprise model at a different dimension means re-embedding every row | Architecture | Phase 1 |
| 4 | Which domains exist, and which roles may read each one? | Data governance | Phase 1 |
| 5 | May question text be stored in the lookup log? | Data governance | Phase 1 |
| 6 | Are the two memory kinds, episode and learning, defined correctly? | Sponsor and architecture | Phase 1 |
| 7 | Who writes the evaluation cases, and what score counts as a pass? | Sponsor | Phase 1 |
| 8 | Which LLM may extract from conversations, and where does it run? | Architecture and security | Phase 3 |
| 9 | May transcripts be kept? If so, for how long, and who handles deletion requests? | Data governance and privacy | Phase 3 |
| 10 | Who approves promotion of a learning into the Enterprise Knowledge/Context Layer, and what confidence counts as holding up enough? | Sponsor, with the Enterprise Governance Layer and Enterprise Knowledge/Context Layer teams | Phase 5 |
| 11 | Is regulated/PII data allowed in any phase? | Privacy and security | Phase 1 |
| 12 | Which model may act as the quality-gate judge and the fresh-agent test model, and may it differ from the extraction model? A different model avoids shared blind spots | Architecture and security | Phase 3 |
| 13 | How is a learning's confidence scored from its outcomes, and does confidence affect recall ranking? | Architecture | Phase 1 |
