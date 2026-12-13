// crates/seahorse-core/src/recall.rs
// Module: R6
// Purpose: run the fused recall query and shape the results
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R6] SECTION 1: embed and query
// NEED:   Embed the question, run recall_fused.sql inside a domain-scoped transaction, and map rows into the response type.
// READ:   https://docs.rs/sqlx/0.9.1/sqlx/fn.query.html
//         https://docs.rs/pgvector/0.4.2/pgvector/
//         docs/04-api-contract.md: POST /v1/recall
// ASK:    How do you bind a pgvector Vector?
//         How do you read a text[] column into Vec<String>?
// DONE:   seahorse-api/tests/recall.rs passes.
// ============================================================
// your code here

// ============================================================
// [R6] SECTION 2: lookup log
// NEED:   Write one lookup row with a fingerprint of the question and the results returned. Store the question text only if governance approves.
// READ:   docs/02-requirements.md: FR-13
// ASK:    Same transaction as the read, or separate? What if the log write fails?
// DONE:   One lookup row per recall.
// ============================================================
// your code here
