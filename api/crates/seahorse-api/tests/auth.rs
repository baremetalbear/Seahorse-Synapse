// crates/seahorse-api/tests/auth.rs
// Module: R9
// Purpose: authentication
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// Each case starts ignored so the workspace compiles. Remove #[ignore] when you write it.
// Async tests need #[tokio::test] instead of #[test].

// ============================================================
// [R9] SECTION 1: missing_token_401
// NEED:   No Authorization header returns 401 in the error shape.
// READ:   docs/04-api-contract.md
// ASK:    Which routes skip auth?
// DONE:   Passes.
// ============================================================
// your code here

#[test]
#[ignore = "not written yet (R9)"]
fn missing_token_401() {}

// ============================================================
// [R9] SECTION 2: domains_from_token
// NEED:   The caller's domains come from the token even if the body names others.
// READ:   docs/04-api-contract.md
// ASK:    What does the body's domain do then?
// DONE:   Passes.
// ============================================================
// your code here

#[test]
#[ignore = "not written yet (R9)"]
fn domains_from_token() {}
