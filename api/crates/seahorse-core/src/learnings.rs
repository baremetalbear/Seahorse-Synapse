// crates/seahorse-core/src/learnings.rs
// Module: R8
// Purpose: read a learning with its evidence, and its history
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R8] SECTION 1: current version
// NEED:   Read the current row of a learning and its evidence.
// READ:   db/queries/learning_evidence.sql
//         docs/04-api-contract.md: GET /v1/learnings/{memory_id}
// ASK:    Which predicate makes a row current, and does your query use the partial index?
// DONE:   GET /v1/learnings returns the contract shape.
// ============================================================
// your code here

// ============================================================
// [R8] SECTION 2: history (API phase 5)
// NEED:   Every version of a learning, oldest first, with both ranges.
// READ:   db/queries/learning_history.sql
//         docs/03-design.md: Time and History
// ASK:    How do you return an open upper bound as null in JSON?
// DONE:   History shows rows A, B and C for the design's example.
// ============================================================
// your code here
