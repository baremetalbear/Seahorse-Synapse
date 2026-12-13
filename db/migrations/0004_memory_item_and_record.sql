-- 0004_memory_item_and_record.sql
-- Module: M5 (move to db/migrations/ when you start M5)
-- Purpose: logical memory identity (memory.item) and versioned records (memory.record)
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- ============================================================
-- [M5] SECTION 1: parent identity table (memory.item)
-- NEED:   One row per logical memory: memory_id uuid PK DEFAULT uuidv7(), domain_id FK, kind CHECK ('learning','episode'), created_at.
-- READ:   https://www.postgresql.org/docs/18/datatype-uuid.html (uuidv7)
--         https://www.postgresql.org/docs/18/ddl-constraints.html
-- ASK:    Why does having memory.item let memory.outcome and knowledge.link use real foreign keys?
-- DONE:   \d+ memory.item shows memory_id as PRIMARY KEY.
-- ============================================================
CREATE TABLE IF NOT EXISTS memory.item (
  memory_id  uuid        PRIMARY KEY DEFAULT uuidv7(),
  domain_id  smallint    NOT NULL REFERENCES memory.domain (domain_id),
  kind       text        NOT NULL CHECK (kind IN ('learning', 'episode')),
  created_at timestamptz NOT NULL DEFAULT now(),
  -- Allows memory.record to FK on (memory_id, domain_id, kind) so a version
  -- can never drift to a different domain or kind than its parent item (ADR-003).
  UNIQUE (memory_id, domain_id, kind)
);

-- ============================================================
-- [M5] SECTION 2: versioned record table (memory.record)
-- NEED:   One row per version: row_id identity PK, memory_id FK to memory.item, kind, domain_id FK, status ('active','retired','promoted'), body, content_hash, source_refs, context_refs, promoted_ref, valid_period tstzrange, recorded_period tstzrange, embedding vector(N), embedding_model.
--         (No labels column — pgvectorscale is dropped. Add tsv in 0008_text_search.sql via ALTER TABLE.)
-- READ:   docs/03-design.md: Schema Design
--         https://www.postgresql.org/docs/18/rangetypes.html
--         https://github.com/pgvector/pgvector
-- ASK:    Which id is shared by all versions of one memory, and which is unique per row?
--         Why is there no confidence column? Where does confidence come from?
--         What happens if the embedding model's dimension changes later?
-- DONE:   \d+ memory.record matches your design note, and inserting a wrong-dimension vector fails.
-- ============================================================
CREATE TABLE IF NOT EXISTS memory.record (
  row_id          bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  memory_id       uuid        NOT NULL,
  kind            text        NOT NULL CHECK (kind IN ('learning', 'episode')),
  domain_id       smallint    NOT NULL REFERENCES memory.domain (domain_id),
  status          text        NOT NULL DEFAULT 'active'
                              CHECK (status IN ('active', 'retired', 'promoted')),
  body            text        NOT NULL,
  content_hash    bytea       NOT NULL,
  source_refs     text[]      NOT NULL DEFAULT '{}',
  context_refs        text[]      NOT NULL DEFAULT '{}',
  promoted_ref    text,
  valid_period    tstzrange   NOT NULL,
  recorded_period tstzrange   NOT NULL DEFAULT tstzrange(now(), NULL),
  embedding       vector(768),
  embedding_model text        NOT NULL,
  -- Composite FK guarantees every version stays in the same domain & kind as memory.item.
  FOREIGN KEY (memory_id, domain_id, kind)
    REFERENCES memory.item (memory_id, domain_id, kind)
);

-- ============================================================
-- [M5] SECTION 3: the version-overlap rule
-- NEED:   Reject two versions of the same memory whose valid time and recorded time both overlap.
-- READ:   https://www.postgresql.org/docs/18/ddl-constraints.html (exclusion constraints)
--         https://www.postgresql.org/docs/18/btree-gist.html
-- ASK:    Which column is compared with =, and which with &&?
--         Why is UNIQUE not enough here?
-- DONE:   db/tests/t04_versions.sql case 2 passes.
-- ============================================================
ALTER TABLE memory.record
  ADD CONSTRAINT record_no_bitemporal_overlap
  EXCLUDE USING gist (
    memory_id       WITH =,
    valid_period    WITH &&,
    recorded_period WITH &&
  );

-- ============================================================
-- [M5] SECTION 4: duplicate rule
-- NEED:   At most one current row per domain, kind and content hash.
-- READ:   https://www.postgresql.org/docs/18/indexes-partial.html
-- ASK:    What makes a row current, and why must the index be partial?
-- DONE:   t04 case 3 passes.
-- ============================================================
CREATE UNIQUE INDEX IF NOT EXISTS record_current_hash
  ON memory.record (domain_id, kind, content_hash)
  WHERE upper_inf(valid_period) AND upper_inf(recorded_period);
