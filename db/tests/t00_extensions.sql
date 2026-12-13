-- t00_extensions.sql
-- Module: M4
-- Purpose: the right extensions are installed
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- Each case is a DO block that RAISEs an exception when the check fails,
-- so psql with ON_ERROR_STOP stops and test.sh fails. Wrap setup in a
-- transaction you roll back, so tests leave no data behind.

-- ============================================================
-- [M4] SECTION 1: case 1: required extensions
-- NEED:   Fail unless every required extension is installed.
-- READ:   https://www.postgresql.org/docs/18/catalog-pg-extension.html
-- ASK:    Should the test also check versions?
-- DONE:   Passes after 0001.
-- ============================================================
DO $$
DECLARE
  ext text;
  required text[] := ARRAY['vector', 'age', 'pg_trgm', 'btree_gist', 'pgaudit'];
BEGIN
  FOREACH ext IN ARRAY required LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = ext) THEN
      RAISE EXCEPTION 'Required extension missing: %', ext;
    END IF;
  END LOOP;
END
$$;

-- ============================================================
-- [M4] SECTION 2: case 2: optional extensions
-- NEED:   Report, but don't fail, for optional ones that are missing.
-- READ:   https://www.postgresql.org/docs/18/plpgsql-errors-and-messages.html
-- ASK:    RAISE NOTICE or EXCEPTION here?
-- DONE:   Prints a notice for any missing.
-- ============================================================
DO $$
DECLARE
  ext text;
  optional text[] := ARRAY['btree_gin', 'pg_cron', 'pg_stat_statements'];
BEGIN
  FOREACH ext IN ARRAY optional LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = ext) THEN
      RAISE NOTICE 'Optional extension not installed: %', ext;
    END IF;
  END LOOP;
END
$$;

