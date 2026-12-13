// crates/seahorse-api/src/routes/health.rs
// Module: R3
// Purpose: liveness and readiness
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R3] SECTION 1: liveness
// NEED:   GET /healthz returns 200 with {"status":"ok"} without touching the database.
// READ:   docs/04-api-contract.md: GET /healthz
//         https://docs.rs/axum/0.8.9/axum/fn.serve.html
// ASK:    Why must liveness not depend on the database?
// DONE:   tests/health.rs case 1 passes.
// ============================================================
// your code here

// ============================================================
// [R3] SECTION 2: readiness
// NEED:   GET /readyz runs a trivial query and returns 200, or 503 in the error shape.
// READ:   docs/04-api-contract.md: GET /readyz
//         https://docs.rs/sqlx/0.9.1/sqlx/
// ASK:    What timeout should the readiness query have?
// DONE:   tests/health.rs case 2 passes with the database stopped.
// ============================================================
// your code here
