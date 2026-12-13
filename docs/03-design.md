# Seahorse PostgreSQL POC: Design

Last reviewed 2026-12-02. Code that implements this design: the skeleton in this folder. The API that sits on top of it: [04-api-contract.md](04-api-contract.md).

## Summary

Seahorse keeps what agents learn by doing the work in one PostgreSQL 18 database. Vectors, text, graph links, history and access control share one transactional store, with no separate vector or graph database. What the enterprise knows, its ontology and knowledge graph, stays in the Enterprise Knowledge/Context Layer; memory never overrides it.

- **Records:** learnings (reusable lessons) and episodes (single runs) share one table in the `memory` schema, told apart by a `kind` column and scoped by domain. Each carries the Context Layer doc or entity IDs it was grounded in.
- **Confidence:** each confirmed success or failure is one row in an append-only outcome log, and a learning's confidence is computed from it.
- **History:** every record carries two time ranges, when it was true and when we recorded it. An exclusion constraint stops two versions from overlapping.
- **Search:** recall merges up to four ranked searches, semantic and keyword from phase 1, fuzzy name and graph from phase 2, into one list. Time is a filter on every search.
- **Graph:** Apache AGE holds our graph of memories and entities, to make recall better. Relational link tables stay the source of truth, so the graph can be rebuilt.
- **Isolation:** row-level security limits each session to its permitted domains. pgAudit logs changes.
- **Changes:** every write also adds an outbox row in the same transaction.
- **Promotion:** a learning that keeps holding up can later be promoted into the Enterprise Knowledge/Context Layer through the Enterprise Evaluation & Governance Layer. That is phase 5 and is designed later.

**Main constraint.** pgvectorscale was planned as a core extension. It is dropped: Tiger Data moved it to maintenance mode in October 2026, and it is not on Azure's PostgreSQL 18 extension list. Azure's equivalent, `pg_diskann`, runs only on Azure. **pgvector HNSW is therefore the baseline everywhere.** The design keeps the vector column and the query operators the same on both, so a later move to `pg_diskann` on Azure changes only the index definition (`notes/decisions/ADR-002`).

## How It Works

An agent recalls memory first, grounds itself in the Enterprise Knowledge/Context Layer, asks the engineer to confirm its plan, then retains the experience. Seahorse stores those runs and lessons in PostgreSQL and returns the most relevant ones, with their confidence, when an agent asks. Three operations move data through the system.

![Data flow: retain, recall, confirm](diagrams/data-flow.svg)

- **Retain** takes a run or a conversation and turns it into an episode and its learnings. It embeds them, links repeats instead of merging them, and links them to entities and Context Layer references. Each write commits the records, any outcome, their links and an outbox event in one transaction.
- **Recall** takes a question. It runs up to four ranked searches at once, merges their results by rank, and returns a trimmed list. Each result shows its confidence, its Context Layer references and which searches found it. The agent then grounds in the Enterprise Knowledge/Context Layer; where the two disagree, the Enterprise Knowledge/Context Layer wins.
- **Confirm** records the engineer's verdict on each run as one outcome row. A learning's confidence is computed from those rows, so it rises with confirmed successes and falls with failures. Hindsight's documentation describes automated policy checks on retain, called Memory Defense, but no human confirmation step.

**What Seahorse stores.** Seahorse stores memories, not transcripts. A conversation is reduced to key points, and the transcript is discarded unless data governance approves keeping it. Hindsight takes the same position, and it also stores its memory in PostgreSQL with pgvector. Its documentation states that "Hindsight does not store conversations" ([Hindsight overview](https://hindsight.vectorize.io/)).

**How this compares with Hindsight.** Hindsight's documented operations are retain, recall and reflect ([retain](https://hindsight.vectorize.io/developer/retain), [recall](https://hindsight.vectorize.io/developer/retrieval), [reflect](https://hindsight.vectorize.io/developer/reflect)).

| Hindsight | Seahorse | Difference |
| --- | --- | --- |
| Retain | Retain | Both track when a fact was true and when it was learned. Hindsight isolates memory by bank and tags. Seahorse isolates by domain with row-level security, keeps every version as a row guarded by an overlap constraint, and computes confidence from confirmed outcomes |
| Recall: semantic, BM25 keyword, graph and temporal search, merged by reciprocal rank fusion, then a cross-encoder reranker | Recall: semantic, keyword, fuzzy name and graph, merged by reciprocal rank fusion, with time as a filter | Seahorse uses PostgreSQL full-text ranking, which is not BM25. A reranker is optional and is not in the POC |
| Reflect: an agentic loop that reasons over memories | Not built | Agents do their own reasoning. Seahorse stores and retrieves |
| No equivalent | Confirm | A person confirms or rejects each run, and that verdict drives confidence |

## Memory Types

Every memory is one of two kinds and belongs to one domain. Neither kind is authoritative: memory is what we learn, and the Enterprise Knowledge/Context Layer holds what we know.

| Kind | What it is | Written by | Agents treat it as |
| --- | --- | --- | --- |
| Learning | A reusable lesson from doing the work, with the Context Layer references it was grounded in | Retain, after a confirmed run (extraction from phase 3) | Provisional, with a confidence computed from confirmed outcomes |
| Episode | One run: the task, the Context Layer doc it was grounded in, the outcome and who confirmed it | Retain, after each run (extraction from phase 3) | History of what happened, and evidence for a learning |

**One run, two memories and an outcome.** The examples below are illustrative, not real data. An engineer in the payments domain asks how to make a production change. Recall finds nothing yet, so the agent grounds in the Enterprise Knowledge/Context Layer, which returns the change process in doc @123. The agent proposes a plan, the engineer confirms it, and the change succeeds.

| Kind | Body | Context Layer references | Status |
| --- | --- | --- | --- |
| Learning | For a production change in payments, follow the change process in Context Layer doc @123. | doc @123 | active |
| Episode | Engineer asked for the change process. Agent used Context Layer doc @123. Plan accepted; change succeeded. | doc @123 | active |

The same transaction adds one row to `memory.outcome`: success, confirmed by the engineer, linking the episode to the learning. The learning starts with one success, so its confidence is low: it is a lesson, not yet a truth. The next engineer who asks gets this learning back first, with its confidence and its link to doc @123, and the agent still grounds in the Enterprise Knowledge/Context Layer before acting.

## Retain

Retain runs in the background. The API records a retain job and returns at once, and the worker carries the source through eight steps. Hindsight's retain also returns immediately while its own background work continues ([Hindsight retain](https://hindsight.vectorize.io/developer/retain)).

![Retain pipeline: eight steps, step 7 is the only write to memory tables](diagrams/retain-pipeline.svg)

**Worked example.** This is step 7 for the run in the Memory Types example. Data-modifying CTEs write the learning, the episode, the outcome and the outbox event in one statement. Labels `{1,1}` and `{1,2}` mean domain 1 with kind code 1 (learning) or 2 (episode). The `$` values are query parameters. The same statement, with literal values in place of the parameters, ran on a local PostgreSQL 16 server.

```sql
BEGIN;
SET LOCAL seahorse.domains = '1';

WITH learning AS (
  INSERT INTO memory.record
    (memory_id, kind, domain_id, body, content_hash, source_refs, context_refs,
     valid_period, embedding, embedding_model)
  VALUES
    ($l_item, 'learning', 1,
     'For a production change in payments, follow the change process in Context Layer doc @123.',
     $l_hash, ARRAY[$run_ref], ARRAY['doc@123'],
     tstzrange($effective_from, NULL), $l_embedding, $model_id)
  RETURNING memory_id
), episode AS (
  INSERT INTO memory.record
    (memory_id, kind, domain_id, body, content_hash, source_refs, context_refs,
     valid_period, embedding, embedding_model)
  VALUES
    ($e_item, 'episode', 1,
     'Engineer asked for the change process. Agent used Context Layer doc @123. Plan accepted; change succeeded.',
     $e_hash, ARRAY[$run_ref], ARRAY['doc@123'],
     tstzrange($run_at, NULL), $e_embedding, $model_id)
  RETURNING memory_id
), outcome AS (
  INSERT INTO memory.outcome (learning_id, episode_id, domain_id, result, confirmed_by)
  SELECT l.memory_id, e.memory_id, 1, 'success', $engineer
  FROM learning l, episode e
  RETURNING outcome_id
)
INSERT INTO ops.outbox (aggregate_id, event_type, payload)
SELECT memory_id, 'memory.retained', jsonb_build_object('kind', 'learning', 'domain_id', 1)
FROM learning;

COMMIT;
```

**Changing a memory.** A change never edits the current row in place.

1. Close the current row by setting the upper bound of `recorded_period` to now. A closed range is what marks a version as replaced; there is no separate status for it.
2. Insert the new version with the same `memory_id`. The exclusion constraint rejects the write if the time ranges overlap.
3. Write the outbox event in the same transaction. `RETURNING OLD/NEW` in PostgreSQL 18 supplies the before and after values.

**Deletes.** Normal changes never delete rows. A pg_cron job hard-deletes rows past their retention period and rows named in a deletion request. pgAudit logs each delete.

**Quality gate.** A candidate memory is written only if a reader with no access to the source conversation can understand it. Without this, recall returns lines like "use the new limit", which is useless to an agent in a developer's editor. The gate runs as the last part of step 2 (extract), before hashing and embedding, so the pipeline stays at eight steps.

The idea is adapted from the goldfish in Google's Elephant-Goldfish Model: a fresh reviewer that has no memory of the conversation and sees only the document ([MindStudio](https://www.mindstudio.ai/blog/google-elephant-goldfish-model-egm), [Stackness](https://stackness.dev/blog/elephant-goldfish-model-spec-driven-development-vs-spec-kit-openspec)). That model reviews design documents, not memories; applying the idea to candidate memories is our adaptation, and it is not part of the Google plugin.

| Layer | Phase | What it checks | Cost |
| --- | --- | --- | --- |
| 1. Deterministic | 1 | Body is not empty and is within length bounds. Domain is one the caller may write. `source_ref` is present. Relative time words ("yesterday", "next week", "recently") with no absolute date are rejected with reason `relative_time`. | No model call |
| 2. Stateless judge | 3, with extraction | A model call that sees only the candidate text, its kind and its domain name. It never sees the conversation or other memories. | One small call per candidate per round |

**What the judge answers.** Three questions, returned as structured output:

1. Restate the claim in one sentence without asking for more context.
2. List every term, name, date or referent the text uses but does not define.
3. Does the text hold more than one claim?

The verdict is `pass` (nothing undefined, one claim), `rewrite` (something undefined, or more than one claim) or `reject` (cannot be restated). On `rewrite`, the extractor, which does have the conversation, rewrites the candidate once using the list of undefined terms. A fresh judge call, again without the conversation, re-judges it. After two rounds a candidate that has not passed is rejected. A rejected candidate is never written to `memory.record`.

**What the gate does not do.** It checks that a memory is understandable, not that it is true. A clear but wrong statement passes. Confidence comes only from confirmed outcomes, and the Enterprise Knowledge/Context Layer stays the authority for what is true.

**Judge model.** If the judge runs on the same model as the extractor, the two may share blind spots; the Stackness write-up notes this for Claude Code reviewers, which default to the same model as the main session. The requirements doc therefore lists the judge model as an open question: use a different model from the extractor where the approved model list allows it.

**Logging.** Every verdict is recorded in `ops.retain_gate_result`. It stores the candidate hash, not the text, so rejected content is not copied into a second table; to debug a rejection, replay from `source_ref`. Reject reasons show which extraction prompts need fixing. The table definition below ran without errors on PostgreSQL 16; it has not been run on 18.

```sql
CREATE TABLE ops.retain_gate_result (
  gate_id         bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  candidate_hash  bytea    NOT NULL,
  domain_id       smallint NOT NULL,
  kind            text     NOT NULL CHECK (kind IN ('learning','episode')),
  round           smallint NOT NULL DEFAULT 1,
  stage           text     NOT NULL CHECK (stage IN ('deterministic','judge')),
  verdict         text     NOT NULL CHECK (verdict IN ('pass','rewrite','reject')),
  reasons         text[]   NOT NULL DEFAULT '{}',
  undefined_terms text[]   NOT NULL DEFAULT '{}',
  judge_model     text,
  prompt_version  text,
  memory_id       uuid,          -- set when the candidate passed and was written
  created_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ON ops.retain_gate_result (domain_id, verdict, created_at);
```

**Cost and latency.** Retain is asynchronous from the agent, so the gate adds time to retain, not to recall. Calls are bounded at two judge rounds per candidate. Whether the gate is worth its cost is decided by the evaluation below: the same recall cases run against a store built with the gate and one built without it.

## Recall

Recall answers one question with one ranked list. Each search finds candidates its own way, and the merge rewards memories that several searches agree on. Hindsight's recall works the same way, with four parallel strategies fused by rank ([Hindsight recall](https://hindsight.vectorize.io/developer/retrieval)).

![Recall: four ranked searches, fused by rank](diagrams/recall.svg)

**The searches:**

| Search | Finds | Query | Phase |
| --- | --- | --- | --- |
| Semantic | Memories with similar meaning | `ORDER BY embedding <=> $qvec LIMIT n` | 1 |
| Keyword | Exact terms, codes and names | `tsv @@ websearch_to_tsquery('english', $qtext)`, ordered by `ts_rank_cd` | 1 |
| Fuzzy name | Misspelled or partial entity names, then the memories linked to them | `name % $term` with `pg_trgm` | 2 |
| Graph | Memories connected to the matched entities or to other memories | Cypher through `cypher()`, at most N hops. Recursive SQL over `knowledge.link` is the fallback | 2 |

Time is a filter, not a ranked search. Every search reads current rows by default (`upper_inf(valid_period) AND upper_inf(recorded_period)`), or the rows true and recorded at a past date for an as-of question (phase 2).

**Merging by rank.** The searches score on different scales, so the merge uses positions, not scores. Each memory's score is:

```latex
\text{score}(d) = \sum_{c \in C} \frac{1}{k + \text{rank}_c(d)}
```

C is the set of searches that returned d. The original paper fixed k at 60 ([Cormack, Clarke and Büttcher, 2009](https://cormack.uwaterloo.ca/cormacksigir09-rrf.pdf)), and Hindsight's documentation uses the same value. Seahorse starts at 60 and tunes k on the evaluation cases (see Recall Evaluation).

**Worked example.** A second engineer asks, "What is the process for making a production change in payments?" The memories are illustrative, with k = 60. The confidence column is shown as raw evidence because the scoring rule is still open.

| Rank | Memory | Semantic rank | Keyword rank | Score | Evidence |
| --- | --- | --- | --- | --- | --- |
| 1 | Learning: follow the change process in doc @123 | 1 | 1 | 2/61 = 0.0328 | 1 success, 0 failures |
| 2 | Episode: change made with doc @123, confirmed | 2 | 2 | 2/62 = 0.0323 | the run behind the learning |
| 3 | Learning: release changes need a second approver | 3 | not found | 1/63 = 0.0159 | 1 success, 0 failures |

The agent receives all three with their evidence and Context Layer references. It grounds in doc @123 in the Enterprise Knowledge/Context Layer, proposes the plan, and the engineer's verdict becomes the learning's second outcome row.

**The same merge in SQL.** This is a phase 1 sketch with two searches. The limit of 50 per search is a starting value to tune.

```sql
WITH semantic AS (
  SELECT row_id, row_number() OVER (ORDER BY embedding <=> $qvec) AS rnk
  FROM memory.record
  WHERE upper_inf(valid_period) AND upper_inf(recorded_period)
  ORDER BY embedding <=> $qvec
  LIMIT 50
),
keyword AS (
  SELECT row_id, row_number() OVER (ORDER BY ts_rank_cd(tsv, q) DESC) AS rnk
  FROM memory.record, websearch_to_tsquery('english', $qtext) AS q
  WHERE tsv @@ q AND upper_inf(valid_period) AND upper_inf(recorded_period)
  ORDER BY ts_rank_cd(tsv, q) DESC
  LIMIT 50
)
SELECT row_id,
       sum(1.0 / ($k + rnk)) AS score,
       array_agg(channel ORDER BY channel) AS channels
FROM (
  SELECT row_id, rnk, 'semantic' AS channel FROM semantic
  UNION ALL
  SELECT row_id, rnk, 'keyword' FROM keyword
) AS hits
GROUP BY row_id
ORDER BY score DESC
LIMIT 10;
```

Row-level security applies to every search, so a memory outside the session's domains is never a candidate.

**Filtered vector search.** A domain filter can leave an approximate index with fewer than n rows:

- **pgvector (the baseline, POC and Azure):** filters apply *after* the index scan, so a recall scoped to a small domain can come back with fewer than `k` rows. Iterative scans were added in 0.8.0 and default to `off`, so every recall transaction must set `hnsw.iterative_scan = relaxed_order` to keep scanning until enough rows pass the filter.
- **pg_diskann (Azure, only if volume demands it):** the Azure documentation does not describe filtering. This is measured on an Azure test server before production.

**Options not in the POC.** By default, Hindsight reranks its top 300 fused candidates with a cross-encoder and packs results into a token budget. Seahorse measures recall without a reranker first, and adds one only if the evaluation shows a gain.

## Confirmation and Promotion

A learning gains or loses confidence only through a person's verdict on a real run. Nothing an agent says becomes trusted on its own, and memory never overrides the Enterprise Knowledge/Context Layer.

![Learning lifecycle: confidence from confirmed outcomes, promotion later](diagrams/learning-lifecycle.svg)

- **Confirm:** after each run the engineer confirms or rejects the plan, and the API appends one row to `memory.outcome`. Rows are never updated or deleted by the application; the role has no `UPDATE` or `DELETE` grant on the table.
- **Confidence:** the view below counts each learning's successes and failures. How those counts become a confidence score, and whether confidence affects ranking, is open question 13 in the requirements. A failure also sends the agent back to Enterprise Knowledge/Context Layer.
- **Change:** if a lesson itself changes, for example the process moves to a new doc, the current row is closed and a new version is added. The section below shows how.
- **Promote (phase 5, designed later):** a learning whose confidence passes the agreed threshold goes through the Enterprise Evaluation & Governance Layer. If accepted, it joins the Enterprise Knowledge/Context Layer graph, linked to the doc it came from. Inside PostgreSQL this sets `status = 'promoted'` and stores the Context Layer reference in `promoted_ref`. Who approves, and what counts as holding up enough, is open question 10.

The outcome table and the evidence view below ran on a local PostgreSQL 16 server. A test confirmed that an application role cannot update an outcome row, and that a session limited to domain 2 sees no outcomes from domain 1. The view uses `security_invoker` so that row-level security applies to the caller, not to the view's owner.

```sql
CREATE TABLE memory.outcome (
  outcome_id   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  learning_id  uuid        NOT NULL REFERENCES memory.item (memory_id),  -- the learning
  episode_id   uuid        NOT NULL REFERENCES memory.item (memory_id),  -- the run
  domain_id    smallint    NOT NULL REFERENCES memory.domain (domain_id),
  result       text        NOT NULL CHECK (result IN ('success', 'failure')),
  confirmed_by text        NOT NULL,
  confirmed_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ON memory.outcome (learning_id);

CREATE VIEW memory.learning_evidence WITH (security_invoker = true) AS
SELECT learning_id,
       count(*) FILTER (WHERE result = 'success') AS successes,
       count(*) FILTER (WHERE result = 'failure') AS failures,
       max(confirmed_at)                          AS last_confirmed
FROM memory.outcome
GROUP BY learning_id;
```

## Recall Evaluation

Recall is good when an agent that has nothing but the returned memories can do its task, so we test exactly that. Two tests answer two different questions.

| Test | Question | Method | Measures |
| --- | --- | --- | --- |
| Retrieval | Did the right rows come back? | Run recall for each case and compare the returned memory keys with the case's gold keys. | recall@k (share of gold keys in the top k); reciprocal rank of the first gold key, averaged over cases |
| Fresh agent | Could an agent with no context act on what came back? | Give a new agent session, with no conversation and no memory tools, only the task and the recalled memories. Score its answer against the case's rubric. | Pass rate |

**Three modes.** Each case is run in the fresh-agent test three ways: `none` (task only), `recalled` (task plus what recall returned) and `oracle` (task plus the hand-picked gold memories). The gaps between them say where a failure comes from:

| Gap | What it means |
| --- | --- |
| `recalled` minus `none` | What memory is worth to the agent |
| `oracle` minus `recalled` | What retrieval loses: the right memory exists but did not come back |
| `oracle` low on its own | The memories themselves are badly written; this is a retain-gate problem, not a retrieval problem |

**Case categories.** Each category maps to a rule already in this design.

| Category | What the case checks | Passes when |
| --- | --- | --- |
| `lookup` | A plain question with one right memory | The answer contains the `must_include` terms |
| `as_of` | A question about what was true or believed on a past date (the rows A, B, C example in Time and History) | The answer reflects the row valid and recorded at that date, not the current one |
| `changed` | A current-state question after a learning changed | The closed version is not returned and not used |
| `domain_denied` | The caller's domains exclude the domain holding the answer | No row from the excluded domain is returned (row-level security) |
| `no_answer` | Nothing relevant is stored | The agent says it does not know and invents nothing |
| `multi_hop` | The answer needs two linked memories (phase 2, graph search) | Both memories are used |

**Cases and results.** Cases are written by hand and are synthetic only; no real customer, production, or regulated data goes into them. They live in the repository as JSONL and are loaded into the tables below. The size is a proposal, not a measured need: start with a few dozen cases, enough to write by hand, and report counts beside percentages because a small set has wide uncertainty. The tables ran without errors on PostgreSQL 16 with a smoke-test insert; they have not been run on 18.

```sql
CREATE TABLE ops.eval_case (
  case_id          text PRIMARY KEY,
  domain_id        smallint NOT NULL,
  category         text NOT NULL CHECK (category IN
                   ('lookup','as_of','changed','domain_denied','no_answer','multi_hop')),
  task             text NOT NULL,
  gold_keys        text[] NOT NULL DEFAULT '{}',
  must_include     text[] NOT NULL DEFAULT '{}',
  must_not_include text[] NOT NULL DEFAULT '{}'
);
CREATE TABLE ops.eval_run (
  run_id     bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  started_at timestamptz NOT NULL DEFAULT now(),
  git_sha    text  NOT NULL,
  config     jsonb NOT NULL      -- k, searches, models, prompt versions
);
CREATE TABLE ops.eval_result (
  run_id          bigint NOT NULL REFERENCES ops.eval_run,
  case_id         text   NOT NULL REFERENCES ops.eval_case,
  mode            text   NOT NULL CHECK (mode IN ('none','recalled','oracle')),
  retrieved_keys  text[] NOT NULL DEFAULT '{}',
  recall_at_k     real,
  reciprocal_rank real,
  passed          boolean NOT NULL,
  answer          text,
  PRIMARY KEY (run_id, case_id, mode)
);
```

**Scoring.** Rule-based checks come first: the `must_include` and `must_not_include` terms, and the returned keys for `domain_denied`. A model judge is used only where an answer is free text, and it runs on a different model from the one that answered.

**What the results decide.**

- **Phase 2 searches.** Fuzzy name and graph searches, and as-of filtering, join the default recall only if they raise recall@k or the pass rate on their own categories (`as_of`, `multi_hop`) without lowering the others.
- **Regressions.** Each run is stored with the git commit and its configuration. A change to an index, a weight, k or a prompt must not fall below the stored baseline. The threshold is set from the first measured baseline, not guessed now.
- **The quality gate.** Run the same cases against a store built with the gate and one built without it. The gate stays only if the numbers justify its cost.
- **Where it runs.** On the container POC in continuous integration, and later against a copy on Azure.

**Limits.** Synthetic cases do not reflect real traffic; sampling real recalls needs a privacy review first. A fresh agent on the same model as the answering agent can share its blind spots. These tests do not measure latency or throughput; a separate load test is needed for those. Google has not published evidence that the Elephant-Goldfish approach improves specs ([Stackness](https://stackness.dev/blog/elephant-goldfish-model-spec-driven-development-vs-spec-kit-openspec)), so we treat the fresh-agent idea as a hypothesis that our own numbers must support.

## Time and History

Every memory row carries two time ranges, so Seahorse can answer both "what was true then" and "what did we believe then". Hindsight also tracks two times for each fact, when the event occurred and when the bank learned it ([Hindsight retain](https://hindsight.vectorize.io/developer/retain)).

| Range | Meaning | Changes when |
| --- | --- | --- |
| `valid_period` | When the statement was true in the world | The world changes, for example a policy takes effect |
| `recorded_period` | When Seahorse held this version | Seahorse learns something new or corrects itself |

**Worked example.** This continues the illustrative change-process example. The learning "follow the change process in doc @123" was recorded on 5 January. On 2 November an engineer's run shows that, from 1 October, the process moved to doc @456. The worker closes one row and adds two:

| Row | Body | valid_period | recorded_period | Meaning |
| --- | --- | --- | --- | --- |
| A | doc @123 | 2026-01-01 onward | 2026-01-05 to 2026-11-02 | What we believed until 2 November |
| B | doc @123 | 2026-01-01 to 2026-10-01 | 2026-11-02 onward | The corrected history: doc @123 applied until October |
| C | doc @456 | 2026-10-01 onward | 2026-11-02 onward | The current lesson |

Rows A and B overlap in valid time but not in recorded time, so the exclusion constraint accepts them. Three questions get three different rows:

| Question | Filter | Answer |
| --- | --- | --- |
| Which doc do we follow now? | `valid_period @> now() AND recorded_period @> now()` | Row C: doc @456 |
| Which doc applied in June 2026? | `valid_period @> '2026-06-15' AND recorded_period @> now()` | Row B: doc @123 |
| What did we believe on 15 October? | `valid_period @> '2026-10-15' AND recorded_period @> '2026-10-15'` | Row A: doc @123 |

The last question supports audit. It shows why an agent pointed to doc @123 on 15 October: that was the lesson on record at the time. These three rows and queries ran on a local PostgreSQL 16 server and returned the answers shown, and a fourth version that overlapped row C was rejected by the exclusion constraint.

**Single-timeline tables.** Agent session state needs only one time range. It uses PostgreSQL 18's temporal primary key, `PRIMARY KEY (session_id, valid_period WITHOUT OVERLAPS)`, which btree_gist supports for the `uuid` column ([CREATE TABLE](https://www.postgresql.org/docs/18/sql-createtable.html)).

## Architecture

![End-to-end architecture: services, five schemas, extensions by deployment](diagrams/architecture.svg)

The diagram source is `diagrams/architecture.excalidraw`; open it at excalidraw.com to edit.

The API and the worker reach memory only through SQL. The worker calls the models during retain. The API calls only the embedding model, to embed each question. Everything stateful lives in one database, so a write, its links and its outbox event commit together. The gateway that agents call sits in front of the Memory API and is outside this document.

## Why PostgreSQL

PostgreSQL covers each part of agent memory with core features or extensions that Azure supports, so one store replaces three.

| Need | How PostgreSQL meets it | Separate system it avoids |
| --- | --- | --- |
| Semantic search | `vector` columns with HNSW or DiskANN indexes | A vector database |
| Entity relationships | Apache AGE graphs queried in openCypher, or recursive SQL over link tables | A graph database |
| Keyword and fuzzy search | Built-in full-text search, plus `pg_trgm` | A search engine |
| History | Range types and exclusion constraints. PostgreSQL 18 adds `WITHOUT OVERLAPS` keys and `PERIOD` foreign keys | Custom versioning code |
| Access control | Roles and row-level security | Filtering in application code |
| Consistency | One transaction covers the record, its links and its outbox event | Two-phase writes across stores |

PostgreSQL 18 features this design uses ([release notes](https://www.postgresql.org/about/news/postgresql-18-released-3142/)):

- `uuidv7()` for time-ordered record ids
- Temporal `WITHOUT OVERLAPS` constraints for single-timeline tables such as agent state
- `RETURNING OLD/NEW`, so a version change can write its outbox row from one statement
- Asynchronous I/O for sequential scans, bitmap heap scans and vacuum. Azure does not allow `io_method = io_uring`

**Trade-offs we accept:**

- **Shared resources:** vector search, graph queries and writes share one server. Heavy index builds compete with queries.
- **Maturity:** AGE runs Cypher through a SQL function, and its performance at our scale is unmeasured.
- **Scale limits:** the POC measures where recall or latency degrades, and that sets the trigger for any later split.

## Extensions

The table lists the extensions, each mapped to a requirement. Azure's PostgreSQL 18 list carries all of them ([Azure list](https://learn.microsoft.com/en-us/azure/postgresql/extensions/concepts-extensions-versions), checked 2026-11-20). pgvectorscale was removed from this list; see Main constraint above and `notes/decisions/ADR-002`.

| Extension | What it does | Why Seahorse needs it | Limits to know |
| --- | --- | --- | --- |
| [pgvector](https://github.com/pgvector/pgvector) (`vector`) | Vector types (`vector`, `halfvec`), distance operators and HNSW and IVFFlat indexes | Stores embeddings and gives the portable ANN index (FR-2, FR-6) | HNSW indexes up to 2,000 dimensions for `vector` and 4,000 for `halfvec`. Filters apply after the index scan, so filtered queries use iterative scans, added in 0.8.0 |
| [pg_diskann](https://learn.microsoft.com/en-us/azure/postgresql/extensions/how-to-use-pgdiskann) | Microsoft's DiskANN index for pgvector columns, with optional product quantization | The DiskANN option on Azure (FR-6) | Azure only, so the POC cannot test it. Indexes built with 0.5.x need a rebuild before 0.6.x inserts. Product quantization is in preview |
| [Apache AGE](https://github.com/apache/age) (`age`) | Graph storage and openCypher queries inside PostgreSQL | Our graph of memories and entities, so recall can follow related memories (FR-9) | Cypher runs through the `cypher()` function. Row-level security support arrived in 1.7.0. Needs `shared_preload_libraries` on Azure |
| [pg_trgm](https://www.postgresql.org/docs/18/pgtrgm.html) | Trigram similarity, with GIN and GiST indexes for `LIKE`, `ILIKE` and regular expressions | Fuzzy matching on entity names, codes and identifiers that full-text search splits badly (FR-7) | A pattern with no trigrams scans the whole index |
| [btree_gin](https://www.postgresql.org/docs/18/btree-gin.html) | GIN operator classes for scalar types | One GIN index covering `domain_id` and the text search column, instead of two indexes combined at query time (FR-7) | Cannot enforce uniqueness |
| [btree_gist](https://www.postgresql.org/docs/18/btree-gist.html) | GiST operator classes for scalar types, including `uuid` | Exclusion constraints that stop overlapping versions, as `EXCLUDE USING gist (memory_id WITH =, valid_period WITH &&, ...)`. Needed for `WITHOUT OVERLAPS` on non-range key columns (FR-4) | None for this use |
| [pg_cron](https://github.com/citusdata/pg_cron) | A cron scheduler inside the database | Retention, cleanup and index upkeep jobs (FR-14) | Installs in one database per cluster. Needs `shared_preload_libraries`. On Azure, jobs cannot run as a named other user |
| [pgAudit](https://github.com/pgaudit/pgaudit) (`pgaudit`) | Session and object audit logging | Audit of writes, deletes and role changes (NFR-4) | Object auditing covers only `SELECT`, `INSERT`, `UPDATE` and `DELETE` |

**Built in, no extension needed:** full-text search (`tsvector`, `websearch_to_tsquery`, `ts_rank_cd`), range types and row-level security. `pg_stat_statements` ships with PostgreSQL as an extension module: it is optional, used for tuning, and needs `CREATE EXTENSION` and a preload (Azure already preloads it). The built-in ranking functions score each document from its own matching lexemes, their frequency and proximity, so they are not BM25, which also uses statistics across the whole collection. The PostgreSQL docs also warn that ranking is expensive because it reads each matching document's `tsvector`.

**Index plan.** Every vector index uses the same `vector` column and the same distance operator, `<=>` for cosine. Only the index definition changes:

```sql
-- Portable baseline (POC and Azure)
CREATE INDEX record_emb_hnsw ON memory.record
  USING hnsw (embedding vector_cosine_ops);

-- Azure only, and only if data volume demands it: pg_diskann
CREATE INDEX record_emb_diskann ON memory.record
  USING diskann (embedding vector_cosine_ops);
```

The swap costs one statement. The column type, the `<=>` cosine operator and every recall query stay identical, which is the whole reason the baseline is portable.

## Schema Design

One database holds five schemas. Grants are set per schema, so each role reaches only the schemas it needs.

| Schema | Holds | Phase |
| --- | --- | --- |
| `memory` | Domains, memory records (learnings and episodes) and the outcome log | 1 |
| `knowledge` | Entities, links between memories and entities, and the AGE graph built from them. Entities carry their Enterprise Knowledge/Context Layer ID where one exists | 2 |
| `agent_state` | Short-lived working state per agent session, on one timeline | 2 |
| `recall_log` | Lookup log and feedback for evaluation | 1 |
| `ops` | Outbox, job runs, retain-gate results, evaluation runs and migration history | 1 |

**The memory record.** Both kinds share one table. Each version of a memory is one row, and `memory_id` ties the versions together. The exclusion constraint rejects two versions of the same memory whose valid and recorded ranges both overlap. Confidence is not a column: it is computed from `memory.outcome`, shown under Confirmation and Promotion.

```sql
CREATE EXTENSION IF NOT EXISTS vector;
CREATE EXTENSION IF NOT EXISTS btree_gist;

CREATE TABLE memory.domain (
  domain_id smallint PRIMARY KEY,
  name      text NOT NULL UNIQUE
);

-- The logical identity of one memory: exactly one row per memory, ever.
-- memory.record is versioned, so memory_id is NOT unique there and cannot be a
-- foreign-key target. memory.outcome and knowledge.link reference this table instead.
CREATE TABLE memory.item (
  memory_id  uuid PRIMARY KEY DEFAULT uuidv7(),
  domain_id  smallint NOT NULL REFERENCES memory.domain (domain_id),
  kind       text NOT NULL CHECK (kind IN ('learning', 'episode')),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE memory.record (
  row_id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  memory_id       uuid       NOT NULL REFERENCES memory.item (memory_id),  -- shared by every version
  kind            text       NOT NULL CHECK (kind IN ('learning', 'episode')),
  domain_id       smallint   NOT NULL REFERENCES memory.domain (domain_id),
  status          text       NOT NULL DEFAULT 'active'
                             CHECK (status IN ('active', 'retired', 'promoted')),
  body            text       NOT NULL,
  content_hash    bytea      NOT NULL,   -- SHA-256 of the normalized body
  source_refs     text[]     NOT NULL,   -- runs or conversations it came from
  context_refs        text[]     NOT NULL DEFAULT '{}',  -- Context Layer doc or entity IDs it was grounded in
  promoted_ref    text,                  -- Context Layer reference after promotion (phase 5)
  valid_period    tstzrange  NOT NULL,   -- when it was true in the world
  recorded_period tstzrange  NOT NULL DEFAULT tstzrange(now(), NULL),  -- when we held it
  embedding       vector(768),           -- 768 = nomic-embed-text (ADR-004). Changing this
                                         -- means re-embedding every row and rebuilding the index
  embedding_model text       NOT NULL,   -- which model made the embedding
  tsv             tsvector GENERATED ALWAYS AS (to_tsvector('english', body)) STORED,
  EXCLUDE USING gist (memory_id WITH =, valid_period WITH &&, recorded_period WITH &&)
);

CREATE UNIQUE INDEX record_current_hash ON memory.record (domain_id, kind, content_hash)
  WHERE upper_inf(valid_period) AND upper_inf(recorded_period);
```

This DDL ran on a local PostgreSQL 16 server, with `gen_random_uuid()` in place of `uuidv7()` and an array in place of `vector`. The tests covered the exclusion constraint, the partial unique index, the row-level security policy and the retain statement above. A version change was accepted, an overlapping version was rejected, and a session limited to domain 2 saw no rows from domain 1. `uuidv7()` and `vector` are checked against their documentation only, until phase 0 runs on PostgreSQL 18.

**Other tables:**

- `memory.outcome`: one row per confirmed success or failure of a learning, append-only. Its definition is under Confirmation and Promotion
- `knowledge.entity`: one row per person, system, process or term, with `domain_id`, `name`, `kind`, `aliases` and, where one exists, `context_id`
- `knowledge.link`: typed edges between memories and entities, such as mentions, relates-to and episode order, with the same two time ranges. This is the source of truth for the graph
- AGE graph `seahorse`: `Entity` and `Memory` vertices, and `MENTIONS`, `RELATES_TO` and `NEXT` edges. The worker builds it from `knowledge.link` by reading the outbox, and can rebuild it at any time. The Enterprise Knowledge/Context Layer's knowledge graph stays the authority; this graph exists to make recall better
- `agent_state.session_state`: uses PostgreSQL 18's temporal key, `PRIMARY KEY (session_id, valid_period WITHOUT OVERLAPS)`
- `ops.outbox`: `event_id`, `occurred_at`, `aggregate_id`, `event_type`, `payload jsonb` and `published_at`
- `recall_log.lookup`: `lookup_id`, `asked_at`, `domain_id`, a query fingerprint, which searches returned which records, and feedback

**Indexes:**

| Index | Type | Serves |
| --- | --- | --- |
| `embedding` | HNSW, or DiskANN, partial on current rows | Semantic search |
| `(domain_id, tsv)` | GIN, using btree_gin | Keyword search within a domain |
| `knowledge.entity (name)` | GIN `gin_trgm_ops` | Fuzzy name matching |
| `(domain_id, kind, content_hash)` | Unique B-tree, partial on current rows | Duplicate detection |
| `(memory_id, valid_period, recorded_period)` | GiST, created by the exclusion constraint | Version overlap checks and time queries |

The current row of a memory is the one whose `valid_period` and `recorded_period` are both open-ended, `upper_inf(...)`. Partial indexes on current rows keep the search indexes smaller than the full history.

## Security

No application connects as a table owner, because PostgreSQL table owners bypass row-level security unless `FORCE ROW LEVEL SECURITY` is set. Roles with `BYPASSRLS` and superusers always bypass it ([PostgreSQL docs](https://www.postgresql.org/docs/18/ddl-rowsecurity.html)).

| Role | Can do | Cannot do |
| --- | --- | --- |
| `seahorse_owner` | Owns the schemas. No login | Used by no application |
| `seahorse_migrator` | Runs versioned migrations | Read memory at run time |
| `seahorse_api` | Recall from its permitted domains; write retain jobs, outcome rows and lookup logs | Change schema, bypass row-level security |
| `seahorse_worker` | Run retain: write records, embeddings, links, outbox events and the graph | Update or delete outcome rows; mark learnings promoted |
| `seahorse_reader` | Read-only recall for evaluation | Write anything |

**Row-level security.** Every memory table enables and forces row-level security. Once it is enabled, a table with no policy shows no rows. Each policy limits rows to the domains allowed for the session:

```sql
ALTER TABLE memory.record ENABLE ROW LEVEL SECURITY;
ALTER TABLE memory.record FORCE ROW LEVEL SECURITY;

CREATE POLICY record_by_domain ON memory.record
  TO seahorse_api, seahorse_worker, seahorse_reader
  USING (domain_id = ANY (string_to_array(current_setting('seahorse.domains', true), ',')::smallint[]));
```

- The caller sets `seahorse.domains` with `SET LOCAL` at the start of each transaction. A client that sends the value as a bind parameter, such as the Rust API, uses `SELECT set_config('seahorse.domains', $1, true)`, which is transaction-local in the same way. When it is not set, the expression matches no rows, so access is denied by default.
- This trusts the application to set the value correctly. If the team wants the database to enforce domains on its own, the alternative is one database role per domain, granted to users. That costs more roles to manage.
- Unique, primary key and foreign key checks bypass row-level security. A duplicate in another domain can therefore be detected even when it is not visible, so the duplicate check includes `domain_id`.

**Other controls:**

- **Audit:** pgAudit session logging for writes and role changes (`pgaudit.log` classes `write` and `role`). Reads are not logged
- **Transport and authentication:** TLS required. SCRAM-SHA-256 for passwords, since PostgreSQL 18 deprecates md5. Microsoft Entra ID on Azure where the platform team allows
- **Graph:** AGE 1.7.0 added row-level security support for graph data. Phase 2 tests that graph queries respect domain limits before graph recall is turned on
- **Data:** the POC holds synthetic or public data only, per NFR-5

## POC Environment and Path to Azure

The POC image starts from the official `postgres:18` image, pinned to the minor version Azure uses (18.6 today), and builds each extension from a pinned release in a separate build stage. The final image keeps only the compiled extension files, so compilers and build toolchains never reach the Nexus scan.

**Build stages:**

1. **pgvector:** build tag `v1.0.0` (verified in `trixie-pgdg`, matching dev image), with `make` and `make install`. Azure currently runs `0.8.7`.
2. **Apache AGE:** build the 1.8.0 release for PostgreSQL 18, the latest upstream release for PostgreSQL 18. Azure lists 1.8.1, which does not appear on the upstream releases page. We build from source to control the base image.
3. **pg_cron and pgAudit:** build pg_cron 1.6.6 or later, the first 1.6 release with PostgreSQL 18 support, and pgAudit 18.0 to match Azure, from their release tags.
4. **Runtime image:** copy the extension files into a clean `postgres:18` image, and set `shared_preload_libraries = 'age,pg_cron,pgaudit,pg_stat_statements'`.

The runtime image carries no Rust toolchain, no `cargo-pgrx` and no C compiler. Dropping pgvectorscale removed the only Rust build stage, which is one fewer layer for the Nexus scan to object to.

**From the POC to Azure:**

| Item | POC Docker image | Azure flexible server, PG 18 |
| --- | --- | --- |
| PostgreSQL | 18.7 | 18.7 for new servers |
| pgvector | 1.0.0 (verified in `trixie-pgdg`; `hnsw.iterative_scan = strict_order` by default) | 0.8.7 (set `hnsw.iterative_scan = relaxed_order` per recall tx) |
| ANN index | HNSW (`pgvector`) | HNSW (`pgvector`), identical. Optional swap to `pg_diskann` 0.6.6 if volume demands it: different index options and tuning |
| Apache AGE | 1.8.0 (latest upstream PG 18 release) | 1.8.1, after allowlisting in `azure.extensions` and adding to `shared_preload_libraries` |
| pg_trgm, btree_gin, btree_gist | Ship with PostgreSQL | Supported; each must be allowlisted |
| pg_cron | 1.6.6 or later | 1.6. Jobs cannot run as a named other user |
| pgAudit | 18.0 | 18.0 |
| Asynchronous I/O | `io_uring` can be tested | `io_uring` not allowed |
| Authentication | SCRAM-SHA-256 | SCRAM-SHA-256 or Microsoft Entra ID |
| Backups and high availability | Not in scope | Provided by the service. Sizing after the POC |

The application SQL stays the same on both. Only the DiskANN index definition, its tuning settings and server parameters differ.

## Risks and Mitigations

Using HNSW on both sides removes what used to be the largest risk here: POC index results now carry over to Azure unchanged.

| Risk | Effect | Mitigation |
| --- | --- | --- |
| HNSW alone may not scale to production volume | A late switch to `pg_diskann` on Azure changes recall and latency | Measure where HNSW degrades in the POC and record the trigger. The swap is one `CREATE INDEX`; re-run the benchmark on an Azure test server before adopting it |
| Filtered vector search returns fewer than k rows | Missed memories in small domains | `hnsw.iterative_scan = relaxed_order` in every recall transaction (it defaults to `off`). Measure recall per domain, not only overall |
| `pg_diskann` filtering behaviour is undocumented | Filtered recall on Azure is unknown until tested there | A short benchmark on an Azure test server before production |
| AGE performance and maturity at our scale are unmeasured | Slow or wrong multi-hop queries | Relational links stay the source of truth. Recursive SQL is the fallback. Phase 2 gate measures both |
| The custom image fails the Nexus scan | Phase 0 stalls, as Hindsight did | Multi-stage build with a minimal runtime image. Scan early and record a disposition for each finding |
| The embedding dimension exceeds index limits | HNSW cannot index the column | Choose the model with the limits in view: 2,000 for `vector`, 4,000 for `halfvec`, 16,000 for `pg_diskann` |
| Extraction produces wrong or sensitive learnings | Bad memory spreads to agents | Learnings start at low confidence and the Enterprise Knowledge/Context Layer stays authoritative. Synthetic data only. A written review rubric |
| Extension upgrades change the index format | Reindex time during an upgrade | `pg_diskann` 0.5 indexes already needed a rebuild for 0.6. Plan reindex windows, and test upgrades in the image first |
| Row-level security depends on the application setting the session value | A bug could widen access | Default-deny when the value is unset, tests for cross-domain reads, and the per-domain role option if the team requires it |

## Sources

Every version number and capability in this document was checked against these pages on 2026-11-18, and the Azure and upstream versions were rechecked on 2026-11-20.

**PostgreSQL**

- [PostgreSQL 18 released](https://www.postgresql.org/about/news/postgresql-18-released-3142/), 25 September 2025
- [CREATE TABLE: WITHOUT OVERLAPS and PERIOD](https://www.postgresql.org/docs/18/sql-createtable.html)
- [Row security policies](https://www.postgresql.org/docs/18/ddl-rowsecurity.html)
- [Full-text search: parsing and ranking](https://www.postgresql.org/docs/18/textsearch-controls.html)
- [pg_trgm](https://www.postgresql.org/docs/18/pgtrgm.html), [btree_gin](https://www.postgresql.org/docs/18/btree-gin.html), [btree_gist](https://www.postgresql.org/docs/18/btree-gist.html)
- [Docker official image tags for postgres 18.6](https://hub.docker.com/_/postgres/tags?name=18.6)

**Extensions**

- [pgvector README](https://github.com/pgvector/pgvector): limits and iterative scans. [Changelog](https://github.com/pgvector/pgvector/blob/master/CHANGELOG.md): latest release 0.8.6, PostgreSQL 18 support since 0.8.1, 0.8.2 released February 2026. [License](https://github.com/pgvector/pgvector/blob/master/LICENSE)
- [pgvectorscale README](https://github.com/timescale/pgvectorscale) and [releases](https://github.com/timescale/pgvectorscale/releases): PostgreSQL License, PG 18 from 0.9.0
- [Apache AGE releases](https://github.com/apache/age/releases) and [Docker tags](https://hub.docker.com/r/apache/age/tags)
- [pg_cron](https://github.com/citusdata/pg_cron)
- [pgAudit](https://github.com/pgaudit/pgaudit)
- [pg_cron releases](https://github.com/citusdata/pg_cron/releases): PostgreSQL 18 support from 1.6.6
- [pgAudit releases](https://github.com/pgaudit/pgaudit/releases): 18.0 and 18.1 for PostgreSQL 18

**Azure Database for PostgreSQL flexible server**

- [Extension versions by PostgreSQL version](https://learn.microsoft.com/en-us/azure/postgresql/extensions/concepts-extensions-versions)
- [Extension considerations](https://learn.microsoft.com/en-us/azure/postgresql/extensions/concepts-extensions-considerations)
- [Supported PostgreSQL versions](https://learn.microsoft.com/en-us/azure/postgresql/configure-maintain/concepts-supported-versions)
- [PostgreSQL 18 now GA on Azure Postgres flexible server](https://techcommunity.microsoft.com/blog/adforpostgresql/-/4469802), 1 December 2025
- [How to use pg_diskann](https://learn.microsoft.com/en-us/azure/postgresql/extensions/how-to-use-pgdiskann)
- [Apache AGE on Azure](https://learn.microsoft.com/en-us/azure/postgresql/azure-ai/generative-ai-age-overview)
- [dbi services: pgvector index guide, March 2026](https://www.dbi-services.com/blog/pgvector-a-guide-for-dba-part-2-indexes-update-march-2026/). Third-party source for `pg_diskann` being available only on Azure
- [Microsoft Entra authentication](https://learn.microsoft.com/en-us/azure/postgresql/security/security-entra-concepts)

**Background**

- [Hindsight overview](https://hindsight.vectorize.io/), [Retain](https://hindsight.vectorize.io/developer/retain), [Recall](https://hindsight.vectorize.io/developer/retrieval) and [Reflect](https://hindsight.vectorize.io/developer/reflect) documentation
- [Hindsight is 20/20: Building Agent Memory that Retains, Recalls, and Reflects](https://arxiv.org/abs/2512.12818), arXiv, December 2025
- [Cormack, Clarke and Büttcher, Reciprocal Rank Fusion, SIGIR 2009](https://cormack.uwaterloo.ca/cormacksigir09-rrf.pdf)
- [Google's Elephant Goldfish Model (EGM): What It Is and How It Works](https://www.mindstudio.ai/blog/google-elephant-goldfish-model-egm), MindStudio. The page says it could not verify authorship against the repository.
- [Elephant Goldfish model next to Spec Kit, OpenSpec and AGENTS.md](https://stackness.dev/blog/elephant-goldfish-model-spec-driven-development-vs-spec-kit-openspec), Stackness. Source for the same-model caveat and for the lack of published evidence. Both pages are secondary; the Google repository itself was not opened.
