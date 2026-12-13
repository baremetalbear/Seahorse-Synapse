// crates/seahorse-api/src/routes/jobs.rs
// Module: R7
// Purpose: GET /v1/jobs/{job_id}
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R7] SECTION 1: handler
// NEED:   Return the job's status and result; 404 for an unknown job or one in another domain.
// READ:   https://docs.rs/axum/0.8.9/axum/extract/struct.Path.html
//         docs/04-api-contract.md: GET /v1/jobs/{job_id}
// ASK:    How do you reject a job id that is not a UUID?
// DONE:   tests/retain.rs status case passes.
// ============================================================
// your code here
