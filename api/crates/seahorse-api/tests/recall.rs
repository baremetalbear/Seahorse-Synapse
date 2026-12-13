// crates/seahorse-api/tests/recall.rs
// Module: R6
// Purpose: recall against the container database
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// Each case starts ignored so the workspace compiles. Remove #[ignore] when you write it.
// Async tests need #[tokio::test] instead of #[test].

// ============================================================
// [R6] SECTION 1: exact_body_ranks_first
// NEED:   A question identical to a stored learning's body returns that learning first, found by both semantic and keyword search.
// READ:   docs/04-api-contract.md: Fake embedder
//         docs/03-design.md: Recall
// ASK:    Why is this the only semantic ranking the fake embedder can promise?
// DONE:   Passes.
// ============================================================
// your code here

#[test]
#[ignore = "not written yet (R6)"]
fn exact_body_ranks_first() {}

// ============================================================
// [R6] SECTION 2: scores_follow_rrf
// NEED:   Each score equals the sum of 1 / (60 + rank) over the searches in found_by.
// READ:   docs/03-design.md: Recall (worked example)
// ASK:    How do you get each search's rank to check this?
// DONE:   Passes.
// ============================================================
// your code here

#[test]
#[ignore = "not written yet (R6)"]
fn scores_follow_rrf() {}

// ============================================================
// [R6] SECTION 3: other_domain_invisible
// NEED:   A catalog-only caller never gets a payments memory.
// READ:   docs/04-api-contract.md
// ASK:    Which sample case checks this?
// DONE:   Passes.
// ============================================================
// your code here

#[test]
#[ignore = "not written yet (R6)"]
fn other_domain_invisible() {}

// ============================================================
// [R6] SECTION 4: bad_k_rejected
// NEED:   k = 0 and k = 51 return 400.
// READ:   docs/04-api-contract.md
// ASK:    Where is this validated?
// DONE:   Passes.
// ============================================================
// your code here

#[test]
#[ignore = "not written yet (R6)"]
fn bad_k_rejected() {}
