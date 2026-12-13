// crates/seahorse-core/tests/fake_embedder.rs
// Module: R5
// Purpose: the Rust fake embedder (offline unit-test stub) matches the contract
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// Each case starts ignored so the workspace compiles. Remove #[ignore] when you write it.
// Async tests need #[tokio::test] instead of #[test].

// ============================================================
// [R5] SECTION 1: same_text_same_vector
// NEED:   Embedding the same text twice gives identical vectors.
// READ:   docs/04-api-contract.md: Fake embedder
// ASK:    What would make this flaky?
// DONE:   Passes.
// ============================================================
// your code here

#[test]
#[ignore = "not written yet (R5)"]
fn same_text_same_vector() {}

// ============================================================
// [R5] SECTION 2: different_text_different_vector
// NEED:   Two distinct texts produce different vectors of the configured dimension.
// READ:   docs/04-api-contract.md: Fake embedder
// ASK:    Why does the fake embedder test plumbing only and not semantic similarity?
// DONE:   Passes.
// ============================================================
// your code here

#[test]
#[ignore = "not written yet (R5)"]
fn different_text_different_vector() {}

// ============================================================
// [R5] SECTION 3: unit_length
// NEED:   Every vector has length 1 within a small tolerance.
// READ:   docs/04-api-contract.md
// ASK:    What tolerance, and why?
// DONE:   Passes.
// ============================================================
// your code here

#[test]
#[ignore = "not written yet (R5)"]
fn unit_length() {}
