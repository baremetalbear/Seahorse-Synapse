-- 0003_memory_domain.sql
-- Module: M3
-- Purpose: the list of business domains that scope every memory
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- ============================================================
-- [M5] SECTION 1: domain table
-- NEED:   A small table of domains with a smallint id and a unique name.
-- READ:   https://www.postgresql.org/docs/18/datatype-numeric.html
-- ASK:    Why use a smallint surrogate key instead of repeating domain name strings on every row?
-- DONE:   You can insert claims and catalog domains.
-- ============================================================
CREATE TABLE IF NOT EXISTS memory.domain (
  domain_id   smallint PRIMARY KEY,
  name        text     NOT NULL UNIQUE,
  -- Two scope levels for this POC: org-wide baseline (0) and business domains (1, 2, ...).
  -- Enterprise can extend this CHECK to add 'team' and 'user' without changing downstream tables.
  scope_level text     NOT NULL DEFAULT 'domain'
                       CHECK (scope_level IN ('org', 'domain')),
  -- Self-referencing FK: domains roll up to their parent org (NULL for root org).
  parent_id   smallint REFERENCES memory.domain (domain_id)
);

-- Seed org root + the synthetic POC domains (1 = payments, 2 = catalog).
INSERT INTO memory.domain (domain_id, name, scope_level, parent_id) VALUES
  (0, 'org',      'org',    NULL),
  (1, 'payments',   'domain', 0),
  (2, 'catalog', 'domain', 0)
ON CONFLICT (domain_id) DO NOTHING;

