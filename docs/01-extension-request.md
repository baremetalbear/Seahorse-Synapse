# Seahorse Memory on PostgreSQL

Approval request for PostgreSQL 18 and its extensions. Last reviewed 2026-12-02.

## Goal

This document asks for approval to run PostgreSQL 18 with five required and five optional extensions for the Episodic Memory Store, the memory layer for our AI agents. It explains what the store does, how PostgreSQL holds it, and why each extension is needed.

The store holds what agents learn by doing the work: what happened on each run, and the lessons that came out of it, each held with a confidence level until confirmed. What the enterprise knows, its ontology and knowledge graph, stays in the Enterprise Knowledge/Context Layer. Memory never overrides the Enterprise Knowledge/Context Layer. A lesson that keeps holding up can later be promoted into the Enterprise Knowledge/Context Layer through the Enterprise Evaluation & Governance Layer.

Storage, search, history and security run inside PostgreSQL. The services around it do extraction and embeddings, and talk to the database only through SQL.

The database has to do five jobs:

- **Retain:** save each run and its lessons once, with provenance (which Context Layer doc, when, the outcome, who confirmed) and a domain (the business area, such as payments).
- **Recall:** find the right memories for a question by meaning, by exact words, by name and through related memories, for now or as of a past date.
- **Confirm:** record each confirmed success or failure, so a lesson's confidence goes up or down.
- **Consolidate:** on a schedule, merge repeats and summarize old episodes.
- **Protect:** show each caller (the agent or person a query runs for) only the domains it may see, keep every change as history, and audit writes.

**Phases:** 0 environment and extensions; 1 retain and recall by meaning and words, with confidence; 2 name matching, graph search and as-of questions; 3 automatic extraction from conversations; 4 consolidation (optional); 5 promotion of proven lessons to the Enterprise Knowledge/Context Layer (designed later).

We test in a PostgreSQL 18 container first. Production is Azure Database for PostgreSQL flexible server.

## Architecture

![Inside PostgreSQL: five schemas, indexes, security and jobs](diagrams/inside-postgres.svg)

Two services write and read through SQL: the Memory API recalls memories and records confirmed outcomes, and the worker retains and consolidates. Inside, row-level security limits every application query to the caller's domains, both memory kinds share one table, outcomes go to an append-only log, and each kind of search has its own index. Promotion to the Enterprise Knowledge/Context Layer is a later phase and sits outside the database.

## What We Store

Both memory kinds live in one table, `memory.record`, told apart by a `kind` column. One table means one search, one set of indexes and one set of security rules.

| Kind | What it is | Example | How agents treat it |
| --- | --- | --- | --- |
| **Learning** | A reusable lesson from doing the work, with its confidence | "For a production change, follow the change process in doc @123." | Provisional: used with its confidence level, and checked against the Enterprise Knowledge/Context Layer |
| **Episode** | One run: the task, the Context Layer doc it was grounded in, the outcome and who confirmed it | "Engineer asked for the change process; agent used doc @123; success; engineer confirmed." | History of what happened, and evidence for a learning |

Outcomes live in a second table, `memory.outcome`: one row per confirmed success or failure of a learning, with the episode it came from, who confirmed it and when. Rows are only added, never changed. A learning's confidence is computed from its outcomes, so each success raises it and each failure lowers it. The scoring rule, and the confidence needed before promotion, are open decisions.

Every record also carries:

- **Memory ID:** one `memory_id` shared by every version of the same memory.
- **Domain:** the business area it belongs to (payments, catalog and so on). Row-level security filters on it.
- **Text and embedding:** the words, plus a vector from the approved embedding model that captures their meaning, and the ID of the model that made it.
- **Context Layer references:** the Context Layer doc or entity IDs the memory was grounded in, such as doc @123.
- **Two time ranges:** when it was true in the business (`valid_period`) and when we recorded it (`recorded_period`). A change closes the old row's `recorded_period` and adds a new row, so no old version is lost.
- **Sources and status:** where it came from, and whether it is active or retired (and, from phase 5, promoted).

The database is split into five schemas, each with one job:

| Schema | Holds |
| --- | --- |
| `memory` | Domains, the memory records and the outcome log |
| `knowledge` | Entities (people, systems, processes), links between memories and entities, and the AGE graph built from those links. Entities carry their Enterprise Knowledge/Context Layer ID where one exists. The Enterprise Knowledge/Context Layer stays the authority; this graph exists to make recall better |
| `agent_state` | Short-lived working state per agent session, kept apart from long-term memory |
| `recall_log` | A log of each lookup, its results and feedback, used to measure recall quality |
| `ops` | The outbox of changes for the worker, retain jobs, quality-gate results, evaluation runs and migration history |

Every table that holds domain data carries a domain column and the same row-level security rule, not only `memory.record`.

## How It Works

An agent recalls memory first, grounds itself in the Enterprise Knowledge/Context Layer, asks the engineer to confirm its plan, then retains the experience. Four flows touch the database for that. Each write is one transaction: the records, their links, any outcome row and an outbox row (a table of changes the worker reads later) are saved together or not at all. The graph catches up afterwards from the outbox.

**Retain: saving a run and its lesson**

1. **Extract and check.** Until phase 3 the Memory API sends the episode and its lesson directly. From phase 3, the worker extracts them from the conversation. Either way, a quality gate rejects any candidate that does not make sense without the original conversation.
2. **Catch exact repeats.** A content hash and a unique index on current rows find the same lesson in the same domain. The new episode links to the existing learning instead of creating a second copy.
3. **Embed.** The worker gets a vector for the text from the approved embedding model.
4. **Link near-repeats.** A vector search finds learnings that say almost the same thing. The new learning is stored and linked to them, not merged.
5. **Match names.** Fuzzy name matching (`pg_trgm`) links the memory to known entities, such as a system or a process (phase 2).
6. **Write once.** One transaction inserts the episode, the learning or its link, the confirmed outcome, the entity links and an outbox row. A new learning starts with low confidence: it is a lesson, not yet a truth.
7. **Update the graph.** The worker reads the outbox and adds the new links to the AGE graph (phase 2). If the graph is lost, it is rebuilt from the links.

**Recall: finding the right memories**

1. **Limit to allowed domains.** The Memory API sets the caller's domains for the transaction (`SET LOCAL`). Row-level security then filters every table the query reads. The application connects with a role that cannot skip row-level security.
2. **Search four ways.** One SQL statement runs up to four ranked searches over learnings and episodes: by meaning (vector index), by exact words (full-text search), by name (`pg_trgm`) and through related memories (AGE graph). The graph search returns record IDs that are joined back to `memory.record`, so row-level security still applies.
3. **Filter by time.** Every search reads current rows by default, or the rows that were true and recorded at a past date for an as-of question.
4. **Merge the lists.** Each search gives a memory a score that falls with its rank, 1 / (60 + rank), and the scores are added up. This is reciprocal rank fusion: a memory ranked well by several searches usually comes out on top.
5. **Return and log.** The top memories come back with their confidence, their Context Layer references and the searches that found them, and the lookup is logged in `recall_log`. The agent then grounds in the Enterprise Knowledge/Context Layer; where the two disagree, the Enterprise Knowledge/Context Layer wins.

Partial indexes cover current rows, so the default case stays fast when each query repeats the same "current" condition the index uses. pgvector applies the domain filter after its index scan, so its iterative scans are turned on to keep enough results for small domains. Phase 1 runs the meaning and word searches; names, graph and as-of questions arrive in phase 2.

**Confirm: confidence goes up or down**

1. The engineer confirms or rejects the agent's plan after the run.
2. The Memory API appends an outcome row to `memory.outcome`: success or failure, who confirmed, when, and which episode. Nothing is updated in place.
3. A learning's confidence is computed from its outcome rows. Each confirmed success raises it; a failure lowers it and sends the agent back to Enterprise Knowledge/Context Layer.
4. If a lesson itself changes, for example the process moves to a new doc, its current row is closed and a new version with the same `memory_id` is added. A constraint stops two versions of the same memory from overlapping in both time ranges.

**Consolidate: tidying memory on a schedule (phase 4, optional)**

This is not designed yet. The likely jobs:

- Merge near-repeat learnings that retain linked.
- Summarize old episodes in a domain into one summary episode. The originals are closed, not deleted.
- Flag learnings whose confidence passes the agreed threshold as ready to promote.
- Apply retention rules.

Retention is the only path that deletes rows: only after the agreed age, and every delete is audited. Every other consolidation write goes through the retain path: quality gate, one transaction, outbox.

**Promote: a proven lesson moves to the Enterprise Knowledge/Context Layer (phase 5, designed later)**

A learning that keeps holding up across people and runs goes through the Enterprise Evaluation & Governance Layer. If accepted, it joins the Enterprise Knowledge/Context Layer graph, linked to the doc it came from. Inside PostgreSQL this only marks the learning as promoted and stores its Context Layer reference. Promotion is a reviewed step, never automatic.

## Extensions

This is the approval request: five extensions are required and five are optional. Each one fills a gap that core PostgreSQL leaves for one of the five jobs.

**Required**

| Extension | What it adds | Job it serves | Without it |
| --- | --- | --- | --- |
| [pgvector](https://github.com/pgvector/pgvector) (`vector`) | A column type for embeddings, and HNSW indexes for fast approximate search by meaning | Recall, Retain | No search by meaning without a separate vector database |
| [Apache AGE](https://github.com/apache/age) (`age`) | A graph of memories and entities inside PostgreSQL, queried with openCypher (a graph query language) | Recall | Following related memories needs long recursive SQL, or a separate graph database |
| [pg\_trgm](https://www.postgresql.org/docs/18/pgtrgm.html) | Fuzzy text matching, with indexes | Retain, Recall | Misspelled names, codes and IDs are missed |
| [btree\_gist](https://www.postgresql.org/docs/18/btree-gist.html) | Lets a GiST constraint compare plain columns, such as `memory_id` or a session ID, alongside time ranges | Retain, Confirm | Nothing stops two overlapping versions of one memory |
| [pgAudit](https://github.com/pgaudit/pgaudit) (`pgaudit`) | Audit logging of the statement classes we turn on: writes and role changes | Protect | No audit trail of who changed memory |

**Optional**

| Extension | What it adds | When we would use it |
| --- | --- | --- |
| [pgvectorscale](https://github.com/timescale/pgvectorscale) (`vectorscale`) | A DiskANN vector index that filters by domain inside the index, when domains are stored as labels in it | POC container only, to test a faster index at large size. Not available on Azure |
| [pg\_diskann](https://learn.microsoft.com/en-us/azure/postgresql/extensions/how-to-use-pgdiskann) | Microsoft's DiskANN index for pgvector columns | Azure only, if HNSW is too slow or too large there |
| [btree\_gin](https://www.postgresql.org/docs/18/btree-gin.html) | One GIN index covering domain plus words | Faster word search within a domain; two separate indexes work without it |
| [pg\_cron](https://github.com/citusdata/pg_cron) | A job scheduler inside the database | Retention and consolidation jobs; an outside scheduler works too |
| [pg\_stat\_statements](https://www.postgresql.org/docs/18/pgstatstatements.html) | Statistics on every query | Finding slow queries during tuning |

**On Azure.** Each extension must be allowed in the server parameter `azure.extensions`, then created with `CREATE EXTENSION`. `age`, `pgaudit` and `pg_cron` must also be added to `shared_preload_libraries`, which needs a server restart ([load libraries](https://learn.microsoft.com/en-us/azure/postgresql/extensions/how-to-load-libraries), [extension versions](https://learn.microsoft.com/en-us/azure/postgresql/extensions/concepts-extensions-versions)). `pg_stat_statements` is already preloaded on every server but still has to be allowed and created ([considerations](https://learn.microsoft.com/en-us/azure/postgresql/extensions/concepts-extensions-considerations)). Because pgvectorscale is not on Azure, the POC compares pgvector HNSW, pgvectorscale and exact search. Which index production uses (HNSW or pg\_diskann) is an open decision for the platform team.

## Built Into PostgreSQL

These core features need no extension, except where noted.

| Feature | What it does for us | Job it serves |
| --- | --- | --- |
| [Full-text search](https://www.postgresql.org/docs/18/textsearch.html) | Finds exact words and phrases, ranked, using a GIN index (which maps each word to the rows that contain it) | Recall |
| [Row-level security](https://www.postgresql.org/docs/18/ddl-rowsecurity.html) | Limits reads and writes to the caller's domains. Superusers, roles with `BYPASSRLS` and table owners skip it, so the application never connects as one of them, and tables use `FORCE ROW LEVEL SECURITY` | Protect |
| [Range types](https://www.postgresql.org/docs/18/rangetypes.html) | Store "from when to when" as one value, with overlap checks | Recall (as-of), Confirm |
| [Partial indexes](https://www.postgresql.org/docs/18/indexes-partial.html) | Index only current rows, so the default recall skips old versions | Recall |
| Transactions | Records, links, outcome and outbox row are saved together or not at all | Retain, Confirm |
| `uuidv7()` (new in 18) | IDs that sort by creation time | Retain |
| `WITHOUT OVERLAPS` keys (new in 18) | One state per agent session at a time, enforced by the key. Uses btree\_gist for the session ID ([CREATE TABLE](https://www.postgresql.org/docs/18/sql-createtable.html)) | Retain (session state) |

See the [PostgreSQL 18 release notes](https://www.postgresql.org/docs/18/release-18.html) for the features new in 18.

## Sources

Version numbers, table definitions and SQL are in the [design document](03-design.md) and the [requirements document](02-requirements.md).

- [PostgreSQL 18 documentation](https://www.postgresql.org/docs/18/index.html)
- [pgvector](https://github.com/pgvector/pgvector), [pgvectorscale](https://github.com/timescale/pgvectorscale), [Apache AGE](https://github.com/apache/age), [pg\_cron](https://github.com/citusdata/pg_cron), [pgAudit](https://github.com/pgaudit/pgaudit)
- [Azure: extension considerations](https://learn.microsoft.com/en-us/azure/postgresql/extensions/concepts-extensions-considerations), [extension versions](https://learn.microsoft.com/en-us/azure/postgresql/extensions/concepts-extensions-versions), [pg\_diskann](https://learn.microsoft.com/en-us/azure/postgresql/extensions/how-to-use-pgdiskann)
- [Cormack, Clarke and Büttcher, Reciprocal Rank Fusion, SIGIR 2009](https://cormack.uwaterloo.ca/cormacksigir09-rrf.pdf)
