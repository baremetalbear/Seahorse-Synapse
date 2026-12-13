// crates/seahorse-api/src/routes/retain.rs
// Module: R7
// Purpose: POST /v1/retain
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R7] SECTION 1: handler
// NEED:   Check the domain is one of the caller's (403 if not), validate the body (400), enqueue the job, return 202.
// READ:   docs/04-api-contract.md: POST /v1/retain
//         https://docs.rs/axum/0.8.9/axum/http/struct.StatusCode.html
// ASK:    The worker always runs the gate. Should the API also run layer 1 for a fast 422? Record the decision.
//         What does the caller do with the job id?
// DONE:   tests/retain.rs enqueue case passes.
// ============================================================
// your code here
