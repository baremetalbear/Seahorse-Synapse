// crates/seahorse-api/tests/retain.rs
// Module: R7
// Purpose: retain through the API and the worker
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// Each case starts ignored so the workspace compiles. Remove #[ignore] when you write it.
// Async tests need #[tokio::test] instead of #[test].

// ============================================================
// [R7] SECTION 1: enqueue_returns_202
// NEED:   A valid run returns 202 with a job id.
// READ:   docs/04-api-contract.md
// ASK:    What makes a run invalid?
// DONE:   Passes.
// ============================================================
// your code here

#[test]
#[ignore = "not written yet (R7)"]
fn enqueue_returns_202() {}

// ============================================================
// [R7] SECTION 2: worker_writes_once
// NEED:   After the worker runs, there is one episode, one outcome and one outbox row; running the same job twice changes nothing.
// READ:   docs/03-design.md: Retain
// ASK:    How do you run the worker inside a test?
// DONE:   Passes.
// ============================================================
// your code here

#[test]
#[ignore = "not written yet (R7)"]
fn worker_writes_once() {}

// ============================================================
// [R7] SECTION 3: gate_rejects
// NEED:   A lesson with a relative time word and no absolute date is rejected with reason relative_time: the job ends failed, or 422 if you chose to gate in the API too.
// READ:   docs/04-api-contract.md
// ASK:    Which did you decide, and where is it recorded?
// DONE:   Passes.
// ============================================================
// your code here

#[test]
#[ignore = "not written yet (R7)"]
fn gate_rejects() {}

// ============================================================
// [R7] SECTION 4: forbidden_domain
// NEED:   A payments-only caller retaining into catalog gets 403.
// READ:   docs/04-api-contract.md
// ASK:    Where is this checked first?
// DONE:   Passes.
// ============================================================
// your code here

#[test]
#[ignore = "not written yet (R7)"]
fn forbidden_domain() {}
