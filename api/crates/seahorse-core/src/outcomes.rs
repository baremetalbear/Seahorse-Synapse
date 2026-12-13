// crates/seahorse-core/src/outcomes.rs
// Module: R8
// Purpose: record an outcome for a learning used in a run
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R8] SECTION 1: record
// NEED:   Run confirm_run.sql in a domain-scoped transaction; return the outcome id, or not-found when either id is invisible.
// READ:   db/queries/confirm_run.sql
//         docs/04-api-contract.md: POST /v1/outcomes
// ASK:    How do you tell 'not visible' from 'does not exist', and should you?
// DONE:   seahorse-api/tests/outcomes.rs passes.
// ============================================================
// your code here
