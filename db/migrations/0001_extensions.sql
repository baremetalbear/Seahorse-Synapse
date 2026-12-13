-- 0001_extensions.sql
-- Module: M4
-- Purpose: install the extensions this database uses
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- ============================================================
-- [M4] SECTION 1: required extensions
-- NEED:   Install vector, age, pg_trgm, btree_gist and pgaudit, safely when re-run.
-- READ:   https://www.postgresql.org/docs/18/sql-createextension.html
--         docs/01-extension-request.md, Extensions
-- ASK:    Which of these need shared_preload_libraries first?
--         What changes on Azure before this can run?
-- DONE:   db/tests/t00_extensions.sql case 1 passes.
-- ============================================================
CREATE EXTENSION IF NOT EXISTS vector;
CREATE EXTENSION IF NOT EXISTS age;
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS btree_gist;
CREATE EXTENSION IF NOT EXISTS pgaudit;

-- ============================================================
-- [M4] SECTION 2: optional extensions
-- NEED:   Install btree_gin, pg_cron and pg_stat_statements. (pgvectorscale is dropped.)
-- READ:   the same table, Optional rows
-- ASK:    pg_cron must live in one database. Is that this one?
-- DONE:   t00 case 2 passes.
-- ============================================================
CREATE EXTENSION IF NOT EXISTS btree_gin;
CREATE EXTENSION IF NOT EXISTS pg_cron;
CREATE EXTENSION IF NOT EXISTS pg_stat_statements;

