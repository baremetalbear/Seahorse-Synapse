// crates/seahorse-api/src/routes/recall.rs
// Module: R6
// Purpose: POST /v1/recall
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R6] SECTION 1: handler
// NEED:   Validate the body, take domains from the authenticated caller, call core recall, return 200.
// READ:   https://docs.rs/axum/0.8.9/axum/extract/index.html
//         https://docs.rs/axum/0.8.9/axum/struct.Json.html
//         docs/04-api-contract.md: POST /v1/recall
// ASK:    Which extractor must come last in the handler arguments, and why?
//         Where does validation live: types, handler or core?
// DONE:   tests/recall.rs passes.
// ============================================================
// your code here
