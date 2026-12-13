-- 0002_schemas_and_roles.sql
-- Module: M3
-- Purpose: create the five schemas and the roles, with least privilege
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- ============================================================
-- [M3] SECTION 1: schemas
-- NEED:   Create memory, knowledge, agent_state, recall_log and ops, owned by a no-login owner role.
-- READ:   https://www.postgresql.org/docs/18/ddl-schemas.html
-- ASK:    Why should no application role own a schema?
-- DONE:   \dn shows five schemas and their owner.
-- ============================================================
-- Create the NOLOGIN owner role first so it can own all 5 schemas below.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'seahorse_owner') THEN
    CREATE ROLE seahorse_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
  END IF;
END
$$;

-- Create the five Seahorse schemas, all owned by seahorse_owner.
CREATE SCHEMA IF NOT EXISTS memory      AUTHORIZATION seahorse_owner;
CREATE SCHEMA IF NOT EXISTS knowledge   AUTHORIZATION seahorse_owner;
CREATE SCHEMA IF NOT EXISTS agent_state AUTHORIZATION seahorse_owner;
CREATE SCHEMA IF NOT EXISTS recall_log  AUTHORIZATION seahorse_owner;
CREATE SCHEMA IF NOT EXISTS ops         AUTHORIZATION seahorse_owner;

-- ============================================================
-- [M3] SECTION 2: roles
-- NEED:   Create the owner, migrator, api, worker and reader roles from the design doc's Security table.
-- READ:   https://www.postgresql.org/docs/18/sql-createrole.html
--         https://www.postgresql.org/docs/18/user-manag.html
-- ASK:    Which roles can log in?
--         Which role must never have BYPASSRLS?
-- DONE:   \du shows the roles with the attributes you chose.
-- ============================================================
-- Create the 4 login roles (none is superuser or BYPASSRLS).
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'seahorse_migrator') THEN
    CREATE ROLE seahorse_migrator LOGIN PASSWORD 'seahorse_migrator'
      NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'seahorse_api') THEN
    CREATE ROLE seahorse_api LOGIN PASSWORD 'seahorse_api'
      NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'seahorse_worker') THEN
    CREATE ROLE seahorse_worker LOGIN PASSWORD 'seahorse_worker'
      NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'seahorse_reader') THEN
    CREATE ROLE seahorse_reader LOGIN PASSWORD 'seahorse_reader'
      NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
  END IF;
END
$$;

-- Allow migrator to act as seahorse_owner when running schema migrations.
GRANT seahorse_owner TO seahorse_migrator;

-- ============================================================
-- [M3] SECTION 3: grants
-- NEED:   Grant each role only the schema and table rights it needs, including for tables created later.
-- READ:   https://www.postgresql.org/docs/18/ddl-priv.html
--         https://www.postgresql.org/docs/18/sql-alterdefaultprivileges.html
-- ASK:    Why are default privileges needed for tables a later migration creates?
-- DONE:   The reader role can't INSERT anywhere.
-- ============================================================
-- 1. Schema USAGE: lets a role look up objects inside the schema.
GRANT USAGE ON SCHEMA memory, knowledge, agent_state, recall_log, ops, ag_catalog
  TO seahorse_api, seahorse_worker;

GRANT USAGE ON SCHEMA memory, knowledge, recall_log
  TO seahorse_reader;

-- 2. Default privileges: automatically apply when future migrations CREATE TABLE.
--    FOR ROLE must match whoever runs CREATE TABLE (seahorse_admin now, seahorse_owner later).
ALTER DEFAULT PRIVILEGES FOR ROLE seahorse_admin IN SCHEMA memory, knowledge, recall_log
  GRANT SELECT ON TABLES TO seahorse_reader;
ALTER DEFAULT PRIVILEGES FOR ROLE seahorse_owner IN SCHEMA memory, knowledge, recall_log
  GRANT SELECT ON TABLES TO seahorse_reader;

-- API: reads memory/knowledge; writes lookup logs, session state, retain jobs (and outcomes in 0007).
ALTER DEFAULT PRIVILEGES FOR ROLE seahorse_admin IN SCHEMA memory, knowledge
  GRANT SELECT ON TABLES TO seahorse_api;
ALTER DEFAULT PRIVILEGES FOR ROLE seahorse_owner IN SCHEMA memory, knowledge
  GRANT SELECT ON TABLES TO seahorse_api;

ALTER DEFAULT PRIVILEGES FOR ROLE seahorse_admin IN SCHEMA recall_log
  GRANT SELECT, INSERT ON TABLES TO seahorse_api;
ALTER DEFAULT PRIVILEGES FOR ROLE seahorse_owner IN SCHEMA recall_log
  GRANT SELECT, INSERT ON TABLES TO seahorse_api;

ALTER DEFAULT PRIVILEGES FOR ROLE seahorse_admin IN SCHEMA agent_state, ops
  GRANT SELECT, INSERT, UPDATE ON TABLES TO seahorse_api;
ALTER DEFAULT PRIVILEGES FOR ROLE seahorse_owner IN SCHEMA agent_state, ops
  GRANT SELECT, INSERT, UPDATE ON TABLES TO seahorse_api;

ALTER DEFAULT PRIVILEGES FOR ROLE seahorse_admin IN SCHEMA recall_log, agent_state, ops
  GRANT USAGE, SELECT ON SEQUENCES TO seahorse_api;
ALTER DEFAULT PRIVILEGES FOR ROLE seahorse_owner IN SCHEMA recall_log, agent_state, ops
  GRANT USAGE, SELECT ON SEQUENCES TO seahorse_api;

-- Worker: writes retained memories, entities/links, and ops/outbox rows.
-- (0007 will revoke UPDATE/DELETE on memory.outcome so outcomes stay append-only.)
ALTER DEFAULT PRIVILEGES FOR ROLE seahorse_admin IN SCHEMA memory, knowledge, ops
  GRANT SELECT, INSERT, UPDATE ON TABLES TO seahorse_worker;
ALTER DEFAULT PRIVILEGES FOR ROLE seahorse_owner IN SCHEMA memory, knowledge, ops
  GRANT SELECT, INSERT, UPDATE ON TABLES TO seahorse_worker;

ALTER DEFAULT PRIVILEGES FOR ROLE seahorse_admin IN SCHEMA memory, knowledge, ops
  GRANT USAGE, SELECT ON SEQUENCES TO seahorse_worker;
ALTER DEFAULT PRIVILEGES FOR ROLE seahorse_owner IN SCHEMA memory, knowledge, ops
  GRANT USAGE, SELECT ON SEQUENCES TO seahorse_worker;

ALTER DEFAULT PRIVILEGES FOR ROLE seahorse_admin IN SCHEMA agent_state, recall_log
  GRANT SELECT ON TABLES TO seahorse_worker;
ALTER DEFAULT PRIVILEGES FOR ROLE seahorse_owner IN SCHEMA agent_state, recall_log
  GRANT SELECT ON TABLES TO seahorse_worker;

