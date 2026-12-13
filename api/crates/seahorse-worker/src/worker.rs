// crates/seahorse-worker/src/worker.rs
// Module: R7
// Purpose: the job loop
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R7] SECTION 1: loop
// NEED:   Claim a batch of jobs, run the retain pipeline for each, mark each done or failed, then sleep briefly when idle.
// READ:   https://tokio.rs/tokio/tutorial/spawning
//         your seahorse-core jobs.rs and retain.rs
// ASK:    One job at a time, or several concurrently? What limits it?
//         How long should the idle sleep be?
// DONE:   seahorse-api/tests/retain.rs worker case passes.
// ============================================================
// your code here

// ============================================================
// [R7] SECTION 2: failures
// NEED:   A failed job records its error and never retries forever.
// READ:   docs/03-design.md: Retain
// ASK:    Which failures should retry, and which never?
// DONE:   A gate rejection ends as failed with its reasons.
// ============================================================
// your code here
