# Seahorse Memory API: Contract

Status: proposed design for the POC, 2026-12-02. It follows `03-design.md` and `02-requirements.md`. Where this document and the design disagree, the design wins and this document is fixed.

The Memory API is a Rust service that agents call to recall memories, retain runs and record outcomes. It is the only way agents reach the database. It exposes the same operations twice: as HTTP endpoints first, then as MCP tools. The worker is a second Rust process that carries retain jobs into the database.

## Phases

The API is built in this order. Each phase ends with its tests passing, and the next phase starts only after that.

| API phase | Delivers | Needs database phase | Rust modules |
| --- | --- | --- | --- |
| 1. Service shell | `GET /healthz`, `GET /readyz`, configuration, logging, graceful shutdown | 0 | R3, R4 |
| 2. Recall | `POST /v1/recall` with semantic and keyword search | 1 | R5, R6 |
| 3. Retain and outcomes | `POST /v1/retain`, `GET /v1/jobs/{job_id}`, the worker, `POST /v1/outcomes`, `GET /v1/learnings/{memory_id}` | 1 | R7, R8 |
| 4. Production basics | Authentication and domain mapping, request ids, tracing, timeouts, body and concurrency limits | 1 | R9, R10, R11 |
| 5. History | `as_of` on recall, `GET /v1/learnings/{memory_id}/history`, fuzzy-name and graph searches | 2 | R6, R8 (extended) |
| 6. MCP over stdio | The four MCP tools, for a local agent such as Claude Code | 1 | R12 |
| 7. MCP over Streamable HTTP | The same tools at `/mcp` on the same server, behind the same authentication | 1 | R13 |

Out of scope here: the gateway in front of the API, LLM extraction from conversations (worker, database phase 3), consolidation (phase 4) and promotion into the Enterprise Knowledge/Context Layer (phase 5).

## Conventions

- Base path `/v1` for memory operations. Health endpoints have no prefix.
- JSON request and response bodies, UTF-8, `Content-Type: application/json`.
- Timestamps are RFC 3339 strings in UTC, for example `2026-09-30T15:00:00Z`.
- Memory ids are the record's `memory_id` (a UUID string). An id names a memory across all its versions.
- Domains are named by their `memory.domain.name`, for example `payments`.
- Every response carries an `x-request-id` header. If the caller sends one, it is kept; otherwise the service creates one.

### Errors

Every error uses one shape and one of these codes:

```json
{ "error": { "code": "not_found", "message": "learning not found", "request_id": "..." } }
```

| HTTP status | `code` | When |
| --- | --- | --- |
| 400 | `invalid_request` | Malformed JSON, a missing field, or a value out of range |
| 401 | `unauthorized` | No token, or a token that fails validation |
| 403 | `forbidden` | The request names a domain the caller may not use |
| 404 | `not_found` | The id does not exist, or exists in a domain the caller cannot see |
| 409 | `conflict` | A write that breaks a uniqueness or version rule |
| 413 | `payload_too_large` | The body is over the limit |
| 422 | `rejected_by_gate` | Only if the API also runs gate layer 1 (an open decision below); `message` lists the reasons |
| 503 | `unavailable` | The database is not reachable, or the server is shutting down |
| 500 | `internal` | Anything else. The message never contains SQL, stack traces or secrets |

A memory in another domain returns 404, not 403. Row-level security hides it, and the API must not reveal that it exists.

## Identity and domains

- Callers send `Authorization: Bearer <token>`.
- The token maps to a caller id and a list of permitted domains. In the POC that mapping comes from a development tokens file (`SEAHORSE_DEV_TOKENS_FILE`). Later it comes from Microsoft Entra ID token validation. Which one the POC demo uses is an open decision.
- The permitted domains always come from the token, never from the request body.
- A request that names a domain (retain) must name one of the caller's domains, or it gets 403.
- The database checks again: every query runs in a transaction that sets `seahorse.domains` to the caller's domain ids, and row-level security filters every table.

## Endpoints

### `GET /healthz`

Liveness. Returns 200 `{"status":"ok"}` while the process runs. It does not touch the database.

### `GET /readyz`

Readiness. Returns 200 `{"status":"ready"}` when a database connection works. Returns 503 with the error shape otherwise. Load balancers send traffic only when this is 200.

### `POST /v1/recall`

Find the memories most relevant to a question, in the caller's domains.

Request:

| Field | Type | Required | Rule |
| --- | --- | --- | --- |
| `question` | string | yes | 1 to 2,000 characters |
| `k` | integer | no | 1 to 50, default 10 |
| `kinds` | array of `"learning"`, `"episode"` | no | Default both |
| `as_of` | object `{ "valid_at": timestamp, "recorded_at": timestamp }` | no | API phase 5. Without it, only current rows are searched |

Response 200:

```json
{
  "lookup_id": "0193...",
  "results": [
    {
      "memory_id": "0193...",
      "kind": "learning",
      "body": "For a production change in payments, follow the change process in Context Layer doc @123.",
      "domain": "payments",
      "context_refs": ["doc@123"],
      "score": 0.0328,
      "found_by": ["keyword", "semantic"],
      "evidence": { "successes": 1, "failures": 0 }
    }
  ]
}
```

- `score` is the reciprocal rank fusion score: the sum of 1 / (k + rank) over the searches that found the memory, with k = 60 (`03-design.md`, Recall).
- `found_by` lists the searches that found it: `semantic` and `keyword` from API phase 2, `fuzzy_name` and `graph` from phase 5.
- `evidence` is `null` for episodes.
- The agent grounds in the Enterprise Knowledge/Context Layer after recall. Where memory and the Enterprise Knowledge/Context Layer disagree, the Enterprise Knowledge/Context Layer wins.
- Each call writes one row to the lookup log in `recall_log`, with a question fingerprint, not the question text, unless governance approves storing text (open question 5 in the requirements).

### `POST /v1/retain`

Queue one confirmed run for the worker. Returns at once.

Request:

| Field | Type | Required | Rule |
| --- | --- | --- | --- |
| `domain` | string | yes | One of the caller's domains |
| `source_ref` | string | yes | The run id, for example `run:payments-001` |
| `happened_at` | timestamp | yes | When the run happened |
| `task` | string | yes | What was asked, 1 to 2,000 characters |
| `episode` | string | yes | Key points of the run, 1 to 4,000 characters |
| `context_refs` | array of strings | yes | Context Layer doc or entity ids the run was grounded in; may be empty |
| `outcome` | `"success"` or `"failure"` | yes | The engineer's verdict |
| `confirmed_by` | string | yes | Who gave the verdict |
| `lesson` | string | no | A new learning to retain, 1 to 2,000 characters |
| `learning_ids` | array of memory ids | no | Existing learnings the run used. Each gets an outcome row |

Response 202: `{"job_id": "0193...", "status": "queued"}`.

The worker then runs the retain pipeline from `03-design.md`: quality gate, hash, embed, catch exact repeats, link near-repeats, and one transaction that writes the episode, the learning or its link, the outcome rows and the outbox row. A candidate that fails the gate ends the job with status `failed` and the gate's reasons.

### `GET /v1/jobs/{job_id}`

Response 200:

```json
{ "job_id": "0193...", "status": "done", "result": { "episode_id": "0193...", "learning_id": "0193..." }, "error": null }
```

`status` is one of `queued`, `running`, `done`, `failed`. A job in another domain returns 404.

### `POST /v1/outcomes`

Record a verdict for a learning used in a run that was already retained.

Request: `learning_id` (memory id), `episode_id` (memory id), `result` (`"success"` or `"failure"`), `confirmed_by` (string). All required.

Response 201: `{"outcome_id": 42}`. If either id is not visible to the caller: 404. Outcome rows are never updated or deleted through the API.

### `GET /v1/learnings/{memory_id}`

Response 200: the current version of a learning.

```json
{
  "memory_id": "0193...",
  "body": "For a production change in payments, follow the change process in Context Layer doc @123.",
  "domain": "payments",
  "status": "active",
  "context_refs": ["doc@123"],
  "valid_from": "2026-01-01T00:00:00Z",
  "recorded_from": "2026-09-30T15:00:05Z",
  "evidence": { "successes": 2, "failures": 0, "last_confirmed": "2026-10-07T16:00:00Z" }
}
```

### `GET /v1/learnings/{memory_id}/history` (API phase 5)

Response 200: every version of the learning, oldest first, each with `body`, `valid_period` and `recorded_period` as `{ "from": timestamp, "to": timestamp or null }`. This is how the rows A, B and C example in `03-design.md` (Time and History) is shown to a caller.

## MCP tools

The MCP server exposes the same operations as tools. Each tool's input matches the HTTP request body, and its result is the HTTP response body as JSON text.

| Tool | Same as | Purpose |
| --- | --- | --- |
| `recall` | `POST /v1/recall` | Find relevant memories |
| `retain_run` | `POST /v1/retain` | Queue a confirmed run |
| `record_outcome` | `POST /v1/outcomes` | Record a verdict for a learning |
| `get_learning` | `GET /v1/learnings/{memory_id}` | Read one learning with its evidence |

Transports, in order:

1. **stdio** (API phase 6): the agent starts the server as a child process. The caller's token is read from the environment.
2. **Streamable HTTP** (API phase 7): the same tools at `/mcp` on the HTTP server, behind the same authentication middleware.

Facts to know, checked on 2026-12-02:

- The current MCP specification revision is `2026-07-28` ([versioning](https://modelcontextprotocol.io/specification/versioning)).
- The official Rust SDK is the `rmcp` crate ([modelcontextprotocol/rust-sdk](https://github.com/modelcontextprotocol/rust-sdk)). Its README states it implements `2026-07-28` and stays compatible with `2025-11-25` and earlier.
- Tools are declared with the `#[tool]`, `#[tool_router]` and `#[tool_handler]` macros.
- The Streamable HTTP server type is `StreamableHttpService`. It is a Tower service that mounts on an axum router.
- The pinned version in `api/Cargo.toml` decides the exact API. Check docs.rs for that version before you write code.

## How the service uses the database

### SQL files

- The service loads the files in `db/queries/` unchanged, for example with `include_str!`. The SQL stays in one place, so the PostgreSQL work and the Rust work never drift apart, and a later port to another language keeps the SQL.
- Query files use `$1`, `$2` and so on for parameters, never psql variables.

| Endpoint or job | SQL file |
| --- | --- |
| `POST /v1/recall` | `recall_fused.sql`; the lookup log insert |
| Worker: retain job | `retain_run.sql` |
| `POST /v1/outcomes` | `confirm_run.sql` |
| `GET /v1/learnings/{memory_id}` | a current-row read, plus `learning_evidence.sql` |
| `GET /v1/learnings/{memory_id}/history` | `recall_time.sql` (history form) |

### One transaction per request

Every request that touches memory runs this shape:

1. Begin a transaction.
2. Set the caller's domains for this transaction only: `SELECT set_config('seahorse.domains', $1, true)`. The third argument `true` makes the setting local to the transaction, like `SET LOCAL` ([configuration functions](https://www.postgresql.org/docs/18/functions-admin.html)). `SET LOCAL` itself cannot take a bind parameter, which is why `set_config` is used.
3. Run the queries.
4. Commit, or roll back on any error.

### Roles

| Process | Connects as | Reason |
| --- | --- | --- |
| Memory API | `seahorse_api` | Reads memory, writes jobs, outcomes and lookup rows |
| Worker | `seahorse_worker` | Writes records, links, outcomes and outbox rows |

Neither role owns tables, is a superuser, or has `BYPASSRLS` (`03-design.md`, Security).

## Fake embedder

The POC runs real embeddings from a local Ollama model (`nomic-embed-text`, 768 dimensions) from R5 onward. The fake embedder below exists only for tests that must not depend on a running model: it is deterministic, needs no network, and lets `tests/{recall,retain}.rs` and the SQL tests run in CI. The algorithm is fixed here so any future implementation produces identical vectors:

1. Take the normalized text as UTF-8 bytes.
2. For each position `i` from 0 to `dim - 1`: compute SHA-256 of the text bytes followed by `i` as a 4-byte big-endian unsigned integer, read the first 4 bytes of the digest as a big-endian unsigned integer `u`, and set `x[i] = (u / 2^32) * 2 - 1`.
3. Divide every `x[i]` by the vector's length (L2 norm), and store as 32-bit floats.

The same text always gives the same vector. Similar texts do not give similar vectors, so the fake embedder tests plumbing, not meaning. Recall quality (M15) is measured only with the real Ollama model. Set the dimension from `SEAHORSE_EMBED_DIM` so the fake and real embedders produce the same width.

## Open decisions

Record each one in `notes/decisions/` before the phase that needs it.

| Decision | Needed by API phase |
| --- | --- |
| Compile-time checked `query!` macros or runtime `query` with tests | 2 |
| May one episode confirm the same learning twice? | 3 |
| An `Idempotency-Key` header for retain, or the content hash alone | 3 |
| The worker always runs the quality gate. Does the API also run layer 1, so a bad candidate gets an immediate 422 instead of a failed job? | 3 |
| How the stdio MCP server is started: an argument to `seahorse-api` or a separate binary | 6 |
| Development tokens or Entra ID for the POC demo | 4 |
| Does confidence affect recall ranking, and how is it scored (requirements, open question 13) | 2 |
| Which embedding model, and at what dimension (requirements, open question 3) | 2 |
