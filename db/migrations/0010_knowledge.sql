-- 0010_knowledge.sql
-- Module: M9 (move to db/migrations/ when you start M9)
-- Purpose: entities and links: the relational source of truth for the graph
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- ============================================================
-- [M9] SECTION 1: entities
-- NEED:   knowledge.entity: people, systems, processes and terms, each in one domain, with a name, aliases and context_id where one exists.
-- READ:   https://www.postgresql.org/docs/18/arrays.html
-- ASK:    Should aliases be an array or a separate table? Decide and note why.
-- DONE:   You can insert sample entities.
-- ============================================================

CREATE TABLE IF NOT EXISTS knowledge.entity (
  entity_id   uuid        PRIMARY KEY DEFAULT uuidv7(),
  domain_id   smallint    NOT NULL REFERENCES memory.domain (domain_id),
  entity_type text        NOT NULL CHECK (entity_type IN ('person', 'system', 'process', 'term', 'doc')),
  name        text        NOT NULL,
  aliases     text[]      NOT NULL DEFAULT '{}',
  context_id      text,
  created_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (domain_id, entity_type, name),
  -- Allows knowledge.link to enforce same-domain edges via composite FKs.
  UNIQUE (entity_id, domain_id)
);

-- ============================================================
-- [M9] SECTION 2: links
-- NEED:   knowledge.link: typed edges between entities and memories (with FK to memory.item and knowledge.entity), with the same two time ranges as memory.record.
-- READ:   https://www.postgresql.org/docs/18/ddl-constraints.html
-- ASK:    How does referencing memory.item enforce referential integrity cleanly?
-- DONE:   db/tests/t09_graph.sql case 1 passes.
-- ============================================================
CREATE TABLE IF NOT EXISTS knowledge.link (
  link_id         bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  domain_id       smallint    NOT NULL REFERENCES memory.domain (domain_id),
  memory_id       uuid        REFERENCES memory.item (memory_id),
  src_entity_id   uuid        NOT NULL,
  dst_entity_id   uuid,
  relation        text        NOT NULL,
  valid_period    tstzrange   NOT NULL DEFAULT tstzrange(now(), NULL),
  recorded_period tstzrange   NOT NULL DEFAULT tstzrange(now(), NULL),
  -- Enforce same-domain links: src and (when set) dst entities must belong to link.domain_id.
  FOREIGN KEY (src_entity_id, domain_id) REFERENCES knowledge.entity (entity_id, domain_id),
  FOREIGN KEY (dst_entity_id, domain_id) REFERENCES knowledge.entity (entity_id, domain_id),
  -- Every link connects src_entity to at least a memory or another entity.
  CHECK (memory_id IS NOT NULL OR dst_entity_id IS NOT NULL)
);

CREATE INDEX IF NOT EXISTS link_domain_src_idx
  ON knowledge.link (domain_id, src_entity_id)
  WHERE upper_inf(valid_period) AND upper_inf(recorded_period);

CREATE INDEX IF NOT EXISTS link_domain_dst_idx
  ON knowledge.link (domain_id, dst_entity_id)
  WHERE upper_inf(valid_period) AND upper_inf(recorded_period);

CREATE INDEX IF NOT EXISTS link_memory_id_idx
  ON knowledge.link (memory_id)
  WHERE memory_id IS NOT NULL;

-- ============================================================
-- [M9] SECTION 3: row-level security
-- NEED:   Enable + FORCE RLS and the same seahorse.domains policy as memory.record.
-- READ:   https://www.postgresql.org/docs/18/ddl-rowsecurity.html
-- ASK:    Can a link connect two domains? Decide, and enforce it.
-- DONE:   Cross-domain link reads return nothing.
-- ============================================================
ALTER TABLE knowledge.entity ENABLE ROW LEVEL SECURITY;
ALTER TABLE knowledge.entity FORCE ROW LEVEL SECURITY;

CREATE POLICY entity_by_domain ON knowledge.entity
  TO seahorse_api, seahorse_worker, seahorse_reader
  USING (
    domain_id = ANY (
      string_to_array(nullif(current_setting('seahorse.domains', true), ''), ',')::smallint[]
    )
  )
  WITH CHECK (
    domain_id = ANY (
      string_to_array(nullif(current_setting('seahorse.domains', true), ''), ',')::smallint[]
    )
  );

ALTER TABLE knowledge.link ENABLE ROW LEVEL SECURITY;
ALTER TABLE knowledge.link FORCE ROW LEVEL SECURITY;

CREATE POLICY link_by_domain ON knowledge.link
  TO seahorse_api, seahorse_worker, seahorse_reader
  USING (
    domain_id = ANY (
      string_to_array(nullif(current_setting('seahorse.domains', true), ''), ',')::smallint[]
    )
  )
  WITH CHECK (
    domain_id = ANY (
      string_to_array(nullif(current_setting('seahorse.domains', true), ''), ',')::smallint[]
    )
  );

-- ============================================================
-- [M9] SECTION 4: fuzzy name index
-- NEED:   A trigram index on knowledge.entity(name) for fuzzy name search.
-- READ:   https://www.postgresql.org/docs/18/pgtrgm.html
-- ASK:    GIN or GiST for trigram search? What does each support?
-- DONE:   t09 fuzzy case passes.
-- ============================================================
CREATE INDEX IF NOT EXISTS entity_name_trgm_gin
  ON knowledge.entity USING gin (name gin_trgm_ops);

-- ============================================================
-- Catalog comments (visible in \d+, Atlas, pgModeler, tbls)
-- ============================================================
COMMENT ON TABLE  knowledge.entity             IS 'Domain-scoped entities (people, systems, processes, terms, docs) mentioned by memories. Relational source of truth projected into Apache AGE.';
COMMENT ON COLUMN knowledge.entity.entity_id   IS 'PostgreSQL 18 UUIDv7 primary key uniquely identifying one entity.';
COMMENT ON COLUMN knowledge.entity.domain_id   IS 'Owning business domain scoping RLS and same-domain edge FKs (FK -> memory.domain).';
COMMENT ON COLUMN knowledge.entity.entity_type IS 'Category: person, system, process, term, or doc.';
COMMENT ON COLUMN knowledge.entity.name        IS 'Canonical entity name; indexed with pg_trgm GIN (entity_name_trgm_gin) for typo-tolerant fuzzy search.';
COMMENT ON COLUMN knowledge.entity.aliases     IS 'Array of short alternate names/abbreviations (e.g., CAB, Change Board); avoids an extra join table.';
COMMENT ON COLUMN knowledge.entity.context_id      IS 'Authoritative Context Layer entity/document ID when one exists (NULL for local/unpromoted entities).';
COMMENT ON COLUMN knowledge.entity.created_at  IS 'UTC timestamp when this entity was first created.';
COMMENT ON INDEX  knowledge.entity_name_trgm_gin IS 'GIN trigram index (pg_trgm) accelerating typo-tolerant %, ILIKE, and similarity() lookups on entity names.';
COMMENT ON POLICY entity_by_domain ON knowledge.entity IS 'Forced RLS policy isolating entity reads and writes to transaction-local seahorse.domains.';

COMMENT ON TABLE  knowledge.link                 IS 'Typed bitemporal edges connecting entities to memories or other entities within one domain. Relational source of truth for WITH RECURSIVE fallback and Apache AGE sync.';
COMMENT ON COLUMN knowledge.link.link_id         IS 'Sequential primary key for each edge row.';
COMMENT ON COLUMN knowledge.link.domain_id       IS 'Business domain scoping RLS; composite FKs guarantee src_entity_id and dst_entity_id belong to this same domain (no cross-domain links).';
COMMENT ON COLUMN knowledge.link.memory_id       IS 'Optional FK -> memory.item(memory_id) when this edge links an entity to a memory.';
COMMENT ON COLUMN knowledge.link.src_entity_id   IS 'Source entity (composite FK -> knowledge.entity(entity_id, domain_id)).';
COMMENT ON COLUMN knowledge.link.dst_entity_id   IS 'Optional target entity (composite FK -> knowledge.entity(entity_id, domain_id)) for entity-to-entity hops.';
COMMENT ON COLUMN knowledge.link.relation        IS 'Typed relationship label (e.g., mentions, grounded_in, uses, depends_on, documented_in).';
COMMENT ON COLUMN knowledge.link.valid_period    IS 'World-time tstzrange when this relationship held.';
COMMENT ON COLUMN knowledge.link.recorded_period IS 'System-time tstzrange when the database held this link.';
COMMENT ON INDEX  knowledge.link_domain_src_idx  IS 'Partial B-tree index on (domain_id, src_entity_id) for current links, accelerating forward graph hops.';
COMMENT ON INDEX  knowledge.link_domain_dst_idx  IS 'Partial B-tree index on (domain_id, dst_entity_id) for current links, accelerating reverse graph hops.';
COMMENT ON INDEX  knowledge.link_memory_id_idx   IS 'Partial B-tree index on memory_id for non-null memory links.';
COMMENT ON POLICY link_by_domain ON knowledge.link IS 'Forced RLS policy isolating link reads and writes to transaction-local seahorse.domains.';
