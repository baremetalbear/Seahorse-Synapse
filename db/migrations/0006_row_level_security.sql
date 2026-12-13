-- 0006_row_level_security.sql
-- Module: M3 (runs AFTER 0004/0005 exist; move to db/migrations/ when you start M3)
-- Purpose: limit every session to its permitted domains
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- ============================================================
-- [M3] SECTION 1: enable and force
-- NEED:   Turn on row-level security for memory.item and memory.record, and force it for the owner too.
-- READ:   https://www.postgresql.org/docs/18/ddl-rowsecurity.html
-- ASK:    What does FORCE change, and who still bypasses it?
-- DONE:   db/tests/t02_rls.sql case 1 passes.
-- ============================================================
ALTER TABLE memory.item ENABLE ROW LEVEL SECURITY;
ALTER TABLE memory.item FORCE ROW LEVEL SECURITY;

ALTER TABLE memory.record ENABLE ROW LEVEL SECURITY;
ALTER TABLE memory.record FORCE ROW LEVEL SECURITY;

ALTER TABLE agent_state.session_state ENABLE ROW LEVEL SECURITY;
ALTER TABLE agent_state.session_state FORCE ROW LEVEL SECURITY;

-- ============================================================
-- [M3] SECTION 2: domain policy
-- NEED:   One policy per table allowing only rows whose domain_id is in current_setting('seahorse.domains', true).
-- READ:   https://www.postgresql.org/docs/18/sql-createpolicy.html
--         https://www.postgresql.org/docs/18/functions-admin.html (current_setting)
-- ASK:    What does your policy return when the setting is missing? Is that safe?
--         USING versus WITH CHECK: which one stops writing into another domain?
-- DONE:   db/tests/t02_rls.sql cases 2 and 3 pass.
-- ============================================================
-- One domain-isolation policy per table for all app/reader roles.
-- USING filters reads (SELECT / existing rows); WITH CHECK guards writes (INSERT / UPDATE).
-- nullif(..., '') ensures both unset (NULL) and empty ('') settings fail closed (0 rows).
CREATE POLICY item_by_domain ON memory.item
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

CREATE POLICY record_by_domain ON memory.record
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

CREATE POLICY session_state_by_domain ON agent_state.session_state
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
