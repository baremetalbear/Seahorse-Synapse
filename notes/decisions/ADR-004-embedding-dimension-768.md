# ADR-004: Embedding column is `vector(768)`, matching `nomic-embed-text`

- Date: 2026-12-12
- Status: accepted (POC-local; the enterprise model remains open question 3)

## Context

`docs/03-design.md` declared `embedding vector(1024)` with the comment "1024 is a placeholder
until the model is approved". `.env.example` and `docs/00-developer-guide.md` both say 768, which
is the output dimension of `nomic-embed-text`, the Ollama model the POC actually runs from R5.

`vector(n)` is a fixed-width type. It is not a placeholder in any useful sense: every row stores
exactly `n` 4-byte floats, and the HNSW index is built for that width. Changing `n` later means
`ALTER TABLE`, re-running the embedding model over every row, and a full index rebuild. The number
has to be right, or at least honestly provisional, from migration `0004`.

## Options

| Option | For | Against |
| --- | --- | --- |
| **768, matching `nomic-embed-text`** | Matches the model actually running locally; smaller rows and a smaller, faster HNSW index; well under pgvector's 2,000-dimension HNSW limit | Must change if the enterprise approves a wider model |
| 1024 as a "placeholder" | Room for a slightly larger model | Nothing emits 1024-dimension vectors here, so every row would be padded or the type would simply be wrong. A placeholder that is never exercised is a bug waiting for M15 |
| `halfvec` or a dimension-agnostic design | Flexibility | Premature. `halfvec` trades precision for size and should be chosen on measured evidence, not in advance |

## Decision

`embedding vector(768)`, sourced from `SEAHORSE_EMBED_DIM` in `.env`, with `embedding_model`
recording which model produced each vector.

## Consequences

- **Easier:** the fake embedder (`docs/04-api-contract.md`) and the real Ollama embedder produce
  the same width, so tests and real recall exercise the same schema.
- **Harder:** if the enterprise approves a different model, every row must be re-embedded. That is
  the real cost of this column and it should be stated plainly when the model decision is taken.
- **The mitigation is already in the schema:** `embedding_model text NOT NULL` makes a mixed-model
  table detectable (`SELECT DISTINCT embedding_model`) rather than silently wrong. Vectors from two
  different models are not comparable, so a migration must re-embed, never mix.
- **Limits to keep in view:** pgvector HNSW indexes up to 2,000 dimensions for `vector`, 4,000 for
  `halfvec`; `pg_diskann` up to 16,000. 768 leaves plenty of headroom.
- **Revisit when:** open question 3 is answered. At that point record the approved model, its
  dimension, and the re-embedding plan as a new ADR that supersedes this one.
