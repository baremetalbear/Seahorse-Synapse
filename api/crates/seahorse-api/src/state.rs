// crates/seahorse-api/src/state.rs
// Module: R3
// Purpose: shared application state
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R3] SECTION 1: state struct
// NEED:   The state every handler needs: settings, the database pool and the embedder.
// READ:   https://docs.rs/axum/0.8.9/axum/extract/struct.State.html
//         https://doc.rust-lang.org/book/ch16-03-shared-state.html
// ASK:    Why is state cloned per request, and how do you keep that cheap?
//         What must never go in shared state?
// DONE:   Handlers receive it through the State extractor.
// ============================================================
// your code here
