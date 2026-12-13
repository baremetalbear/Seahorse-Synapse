// crates/seahorse-api/src/error.rs
// Module: R4
// Purpose: turn core errors into the contract's HTTP error shape
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R4] SECTION 1: api error
// NEED:   A local error type that wraps the core error, because a foreign trait (IntoResponse) can't be implemented on a foreign type.
// READ:   https://doc.rust-lang.org/reference/items/implementations.html#orphan-rules
//         https://docs.rs/axum/0.8.9/axum/response/trait.IntoResponse.html
// ASK:    Why does the orphan rule force this wrapper?
// DONE:   Handlers return Result<_, ApiError>.
// ============================================================
// your code here

// ============================================================
// [R4] SECTION 2: status and body
// NEED:   Map each variant to the contract's status and code, include the request id, and log internals without sending them.
// READ:   docs/04-api-contract.md: Errors
//         https://docs.rs/axum/0.8.9/axum/response/index.html
// ASK:    Why does a hidden domain row return 404 and not 403?
// DONE:   Error tests match the contract table.
// ============================================================
// your code here
