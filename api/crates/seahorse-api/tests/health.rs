// crates/seahorse-api/tests/health.rs
// Module: R3
// Purpose: health endpoints
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// Each case starts ignored so the workspace compiles. Remove #[ignore] when you write it.
// Async tests need #[tokio::test] instead of #[test].

// ============================================================
// [R3] SECTION 1: healthz_ok
// NEED:   GET /healthz returns 200 and {"status":"ok"}.
// READ:   https://docs.rs/axum/0.8.9/axum/
// ASK:    Test the router directly, or a running server?
// DONE:   Passes.
// ============================================================
// your code here

#[test]
#[ignore = "not written yet (R3)"]
fn healthz_ok() {}

// ============================================================
// [R3] SECTION 2: readyz_unavailable_without_db
// NEED:   GET /readyz returns 503 when the database is down.
// READ:   docs/04-api-contract.md
// ASK:    How do you simulate a down database?
// DONE:   Passes.
// ============================================================
// your code here

#[test]
#[ignore = "not written yet (R3)"]
fn readyz_unavailable_without_db() {}
