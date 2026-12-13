-- 0008_text_search.sql
-- Module: M6 (move to db/migrations/ when you start M6)
-- Purpose: add generated tsvector column (without editing 0004) and GIN index
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- ============================================================
-- [M6] SECTION 1: generated tsvector column
-- NEED:   ALTER TABLE memory.record ADD COLUMN tsv tsvector GENERATED ALWAYS AS (to_tsvector('english', body)) STORED.
-- READ:   https://www.postgresql.org/docs/18/ddl-generated-columns.html
-- ASK:    PostgreSQL 18 defaults generated columns to VIRTUAL. Can a VIRTUAL generated column carry a GIN index?
--         Why add this in 0008 instead of editing 0004?
-- DONE:   \d+ memory.record shows tsv as a STORED generated column.
-- ============================================================
ALTER TABLE memory.record
  ADD COLUMN IF NOT EXISTS tsv tsvector
  GENERATED ALWAYS AS (to_tsvector('english', body)) STORED;

-- ============================================================
-- [M6] SECTION 2: text-search index
-- NEED:   One GIN index on (domain_id, tsv) using btree_gin so keyword search within a domain is fast.
-- READ:   https://www.postgresql.org/docs/18/textsearch-indexes.html
--         https://www.postgresql.org/docs/18/btree-gin.html
-- ASK:    Why one GIN index on (domain_id, tsv) instead of two indexes?
-- DONE:   db/tests/t06_text_search.sql passes and EXPLAIN shows your index.
-- ============================================================
CREATE INDEX IF NOT EXISTS record_domain_tsv_gin
  ON memory.record USING gin (domain_id, tsv)
  WHERE upper_inf(valid_period) AND upper_inf(recorded_period);
