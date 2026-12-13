# ADR-003: A separate `memory.item` identity table above the versioned `memory.record`

- Date: 2026-12-12
- Status: accepted

## Context

`memory.record` is bitemporal: one logical memory has many rows, one per version, distinguished by
`valid_period` and `recorded_period`. Its primary key is the surrogate `row_id`, and `memory_id` is
repeated across every version of the same memory.

That creates a referential-integrity hole. `memory.outcome.learning_id`, `memory.outcome.episode_id`
and `knowledge.link` all need to point at *a memory*, not at *one version of a memory*. But
`memory_id` is not unique in `memory.record`, and PostgreSQL requires a foreign key to reference a
unique or primary key. The design document's original schema therefore declared these columns as
bare `uuid NOT NULL` with no `REFERENCES` clause at all.

The practical consequence: nothing stops an outcome row from being written against a `learning_id`
that never existed, or that was hard-deleted by the retention job. Confidence is computed from that
table (FR-5), so a dangling outcome silently corrupts a learning's confidence — and that is the one
number this whole system exists to produce.

## Options

| Option | For | Against |
| --- | --- | --- |
| No FK, application enforces it | No schema change | Integrity depends on every caller being correct, including the worker, future migrations and ad-hoc SQL. Exactly what the "one transactional store" argument is meant to avoid |
| Unique index on `(memory_id)` in `memory.record` | No new table | Impossible: versioning requires multiple rows per `memory_id` |
| **Parent `memory.item` table holding one row per memory** | Real FKs for outcomes and graph links; a stable place for identity-level attributes (`domain_id`, `kind`, `created_at`); `ON DELETE` behaviour becomes explicit and auditable | One extra table, one extra insert per new memory, and one join when identity attributes are needed |
| PG 18 temporal foreign keys (`PERIOD` / `WITHOUT OVERLAPS`) | Native and elegant | Solves version-to-version references, not "point at the memory regardless of version", which is what outcomes need |

## Decision

Add `memory.item` as the logical identity table. `memory.record` holds its versions and references
it. `memory.outcome` and `knowledge.link` foreign-key to `memory.item (memory_id)`.

```sql
CREATE TABLE memory.item (
  memory_id  uuid PRIMARY KEY DEFAULT uuidv7(),
  domain_id  smallint NOT NULL REFERENCES memory.domain (domain_id),
  kind       text NOT NULL CHECK (kind IN ('learning', 'episode')),
  created_at timestamptz NOT NULL DEFAULT now()
);
```

`uuidv7()` is used because PostgreSQL 18 provides it and it is time-ordered, which keeps the
primary-key index's inserts at the right-hand edge instead of scattering them like `uuidv4`.

## Consequences

- **Easier:** outcomes and graph links cannot dangle. Retention deletes now fail loudly instead of
  orphaning evidence, which forces the deletion order to be written down.
- **Harder:** `retain_run.sql` must insert into `memory.item` before `memory.record` in the same
  transaction. `memory.item` is domain-scoped, so it needs its own RLS policy in
  `0006_row_level_security.sql` — one more table on the list in `AGENTS.md`.
- **Known redundancy (resolved in `0004`):** `domain_id` and `kind` appear on both `item` and
  `record` so `record` can evaluate RLS and the partial unique index without a join. To prevent
  drift, `0004_memory_item_and_record.sql` adds `UNIQUE (memory_id, domain_id, kind)` on
  `memory.item` and a matching composite foreign key on `memory.record`.
- **Revisit if:** the extra join shows up in `EXPLAIN (ANALYZE, BUFFERS)` on the recall path.
