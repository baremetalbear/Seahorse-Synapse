// crates/seahorse-api/src/app.rs
// Module: R3
// Purpose: build the router: routes, state and middleware layers
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R3] SECTION 1: routes
// NEED:   Mount the health routes now; add each /v1 route in the module that writes it.
// READ:   https://docs.rs/axum/0.8.9/axum/struct.Router.html
//         docs/04-api-contract.md: Endpoints
// ASK:    Path parameters in axum 0.8 are written as {id}. What did older versions use?
// DONE:   All contract routes respond (R3 to R8).
// ============================================================
// your code here

// ============================================================
// [R3] SECTION 2: layers
// NEED:   Request id, tracing, timeout, body limit and concurrency limit (R10, R11).
// READ:   https://docs.rs/tower-http/0.7.1/tower_http/
//         https://docs.rs/tower/0.5.3/tower/
//         https://docs.rs/axum/0.8.9/axum/middleware/index.html
// ASK:    In which order do layers run, and why does it matter for the request id?
// DONE:   Every response has x-request-id.
// ============================================================
// your code here
