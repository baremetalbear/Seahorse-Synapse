# ADR-002: Drop pgvectorscale; pgvector HNSW is the ANN baseline everywhere

- Date: 2026-12-12
- Status: accepted (closes open question 1 in `docs/02-requirements.md`)

## Context

The platform team originally planned pgvectorscale (`vectorscale`) as a core extension, for its
StreamingDiskANN index and its ability to filter on `smallint[]` labels *inside* the index scan.
Two facts, checked on 2026-12-12, closed the question.

1. **Upstream moved it to maintenance mode.** In October 2026 Tiger Data (Timescale) announced
   pgvectorscale enters maintenance mode, with new vector-search work going into a separate alpha
   extension, `pg_vectorsearch` (PRISM index).
   PostgreSQL 18 support was *not* the blocker: it landed upstream in
   [PR #254](https://github.com/timescale/pgvectorscale/pull/254) (merged 28 Oct 2025, closing
   [issue #249](https://github.com/timescale/pgvectorscale/issues/249)) and shipped in 0.9.0.
2. **It is not on Azure.** pgvectorscale is absent from Azure Database for PostgreSQL flexible
   server's PG 18 extension list. Azure's DiskANN equivalent, `pg_diskann` 0.6.6, runs only on
   Azure and so cannot be tested in the POC.

Taken together: the POC would spend its index-tuning effort on a maintenance-mode extension that
can never run in production. Any recall and latency numbers it produced would not transfer.

A third fact made the choice easier. pgvectorscale is written in Rust and installs through
`cargo-pgrx`, which means a Rust toolchain in the image build. Removing it removes the only Rust
build stage from `container/Containerfile` — fewer layers and fewer packages for the Nexus scan,
which is the failure that killed Hindsight in the first place.

## Options

These are the three options listed in the requirements document.

| Option | For | Against |
| --- | --- | --- |
| 1. pgvectorscale in the POC, `pg_diskann` on Azure | Exercises a DiskANN index locally | Tuning does not carry over; two different extensions; maintenance-mode dependency; Rust toolchain in the image |
| 2. Ask Microsoft to support pgvectorscale on Azure | Would make POC results transfer | Now moot: upstream is in maintenance mode, so Azure is very unlikely to add it |
| 3. **pgvector HNSW as the baseline everywhere** | Same extension (`vector`, HNSW) in the POC (`1.0.0` from `trixie-pgdg`, verified live) and on Azure (`0.8.7`), so tuning transfers; no extra build stage; `pg_diskann` stays available later | HNSW may not scale as well as DiskANN at large volume; that limit is measured rather than assumed |

## Decision

**Option 3.** pgvector HNSW (`1.0.0` in the POC, `0.8.7` on Azure) is the approximate-nearest-neighbour index everywhere. `pg_diskann` is a production-only index swap, adopted only if measured data volume demands it.

The swap is deliberately cheap: the column stays `vector(768)`, the distance operator stays `<=>`
(cosine), and every recall query is unchanged. Only the `CREATE INDEX` statement differs.

## Consequences

- **Easier:** POC benchmark numbers carry over to Azure. One fewer extension to build, pin, scan
  and patch. No Rust in the database image.
- **Harder:** no in-index label filtering. pgvector applies the domain filter *after* the index
  scan, so a recall scoped to a small domain can return fewer than `k` rows if iterative scans are
  off. Verified live on PG 18.7: `pgvector 1.0.0` defaults `hnsw.iterative_scan` to `strict_order`,
  whereas Azure `0.8.7` defaults it to `off` — so every recall transaction should still set
  `SET LOCAL hnsw.iterative_scan = relaxed_order;` for Azure portability. `db/tests/t07_vectors.sql`
  proves filtered recall works.
- **Dropped work:** the `labels smallint[]` column existed only to feed the pgvectorscale index.
  It is removed from the schema in `docs/03-design.md`.
- **Revisit if:** the POC measures HNSW recall or p95 latency degrading at the expected production
  volume. The trigger value is recorded in the M15 evaluation results, and the next step is a
  `pg_diskann` benchmark on an Azure test server — not a local experiment.
