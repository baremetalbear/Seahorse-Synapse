# api/: the Seahorse Memory API in Rust

PROVIDED overview. The learning path is `docs/06-learning-guide-rust-api.md` (modules R0 to R15).
The contract the service implements is `docs/04-api-contract.md`.

| Crate | What it holds |
| --- | --- |
| `seahorse-core` | Types, errors, configuration, the embedder, SQL loading and every database call. No HTTP |
| `seahorse-api` | The axum HTTP server (API phases 1 to 5) and the MCP server (phases 6 and 7) |
| `seahorse-worker` | The retain job loop: claims jobs and runs the retain pipeline |

The service loads the SQL files in `../db/queries/` unchanged. Write the SQL in the PostgreSQL
modules first; the Rust modules call it.

```
make api-check    # cargo check --workspace (works from day one)
make api-test     # cargo test --workspace
make api-run      # run the HTTP server
make worker-run   # run the worker
```

Every file you write is split into sections with NEED, READ, ASK and DONE comments, the same as
the PostgreSQL skeleton.
