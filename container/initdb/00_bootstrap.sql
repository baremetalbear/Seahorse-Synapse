-- 00_bootstrap.sql
-- Module: M0
-- Purpose: runs once, on the very first start of an empty data volume
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- ============================================================
-- [M0] SECTION 1: prove the script ran
-- NEED:   Leave a visible sign that this script ran, so you can tell first start from restart.
-- READ:   https://hub.docker.com/_/postgres (initialization scripts)
-- ASK:    Why should real schema changes live in db/migrations and not here?
--         What happens to this script after `make reset`?
-- DONE:   You can show the sign after a fresh start, and explain why it is absent after a restart.
-- ============================================================

CREATE TABLE IF NOT EXISTS public.bootstrap_marker (
    bootstrapped_at timestamptz NOT NULL DEFAULT now(),
    note            text        NOT NULL
);

INSERT INTO public.bootstrap_marker (note)
VALUES ('seahorse first-boot initdb ran');
