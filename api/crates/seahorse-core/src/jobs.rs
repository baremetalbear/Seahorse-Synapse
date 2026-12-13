// crates/seahorse-core/src/jobs.rs
// Module: R7
// Purpose: the retain job queue: enqueue, claim, finish
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R7] SECTION 1: enqueue
// NEED:   Insert a retain job with the request payload and the caller's domain; return the job id.
// READ:   db/migrations/0011_ops_and_recall_log.sql (your table)
//         https://docs.rs/sqlx/0.9.1/sqlx/fn.query_scalar.html
// ASK:    Which role inserts jobs, and which reads them?
// DONE:   POST /v1/retain returns 202 with a job id.
// ============================================================
// your code here

// ============================================================
// [R7] SECTION 2: claim
// NEED:   Claim up to n queued jobs with FOR UPDATE SKIP LOCKED and mark them running.
// READ:   https://www.postgresql.org/docs/18/sql-select.html#SQL-FOR-UPDATE-SHARE
// ASK:    What happens to a running job if the worker crashes?
//         How long may a claim stay open?
// DONE:   Two workers never claim the same job (worker test).
// ============================================================
// your code here

// ============================================================
// [R7] SECTION 3: finish
// NEED:   Mark a job done with its result, or failed with its error.
// READ:   docs/04-api-contract.md: GET /v1/jobs/{job_id}
// ASK:    What should the job row keep when it fails?
// DONE:   GET /v1/jobs shows done or failed.
// ============================================================
// your code here
