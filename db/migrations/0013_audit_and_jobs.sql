-- 0013_audit_and_jobs.sql
-- Module: M13
-- Purpose: audit settings and scheduled jobs
-- Rule: write every section yourself. Ask the tutor for hints, not answers.

-- ============================================================
-- [M13] SECTION 1: object audit
-- NEED:   Audit writes and deletes on memory.record.
-- READ:   https://github.com/pgaudit/pgaudit (object audit, pgaudit.role)
-- ASK:    Session audit or object audit, and why?
-- DONE:   A delete shows in the log.
-- ============================================================
-- Object audit role: pgAudit (configured via pgaudit.role = 'seahorse_auditor' in seahorse.conf)
-- logs every operation granted to this NOLOGIN role on the target tables, without noisy SELECT spam.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'seahorse_auditor') THEN
    CREATE ROLE seahorse_auditor NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
  END IF;
END
$$;

GRANT INSERT, UPDATE, DELETE ON memory.record, memory.item, memory.outcome TO seahorse_auditor;

COMMENT ON ROLE seahorse_auditor IS 'NOLOGIN pgAudit object-audit role: any INSERT, UPDATE, or DELETE on memory.record, memory.item, or memory.outcome emits an AUDIT: OBJECT log line (NFR-4).';

-- ============================================================
-- [M13] SECTION 2: retention job
-- NEED:   A scheduled job that removes rows past retention, and only those.
-- READ:   https://github.com/citusdata/pg_cron
-- ASK:    How do you test a schedule without waiting a day?
-- DONE:   cron.job_run_details shows a successful run.
-- ============================================================
CREATE OR REPLACE FUNCTION ops.run_retention(older_than interval DEFAULT interval '90 days')
RETURNS bigint
LANGUAGE plpgsql
AS $$
DECLARE
  deleted_count bigint;
BEGIN
  -- Hard-delete ONLY closed historical versions whose recorded_period ended before cutoff.
  -- Current rows (upper_inf(recorded_period)) are NEVER touched.
  DELETE FROM memory.record
  WHERE NOT upper_inf(recorded_period)
    AND upper(recorded_period) < now() - older_than;

  GET DIAGNOSTICS deleted_count = ROW_COUNT;
  RETURN deleted_count;
END
$$;

COMMENT ON FUNCTION ops.run_retention(interval) IS 'Scheduled retention cleanup (FR-14): hard-deletes only closed historical memory.record rows older than the given interval; audited automatically by pgAudit.';

-- Schedule daily at 03:00 UTC (idempotent: replace existing job of the same name if re-run).
DO $$
DECLARE
  existing_id bigint;
BEGIN
  SELECT jobid INTO existing_id FROM cron.job WHERE jobname = 'seahorse-retention';
  IF existing_id IS NOT NULL THEN
    PERFORM cron.unschedule(existing_id);
  END IF;
  PERFORM cron.schedule(
    'seahorse-retention',
    '0 3 * * *',
    $job$SELECT ops.run_retention(interval '90 days');$job$
  );
END
$$;

