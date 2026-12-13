// crates/seahorse-api/src/limits.rs
// Module: R11
// Purpose: protect the service: timeouts, body size, concurrency
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R11] SECTION 1: timeouts and body limit
// NEED:   A request timeout and a maximum body size, with the contract's 413.
// READ:   https://docs.rs/tower-http/0.7.1/tower_http/timeout/index.html
//         https://docs.rs/tower-http/0.7.1/tower_http/limit/index.html
// ASK:    What timeout fits recall, and what fits retain enqueue?
// DONE:   A too-large body gets 413 in the error shape.
// ============================================================
// your code here

// ============================================================
// [R11] SECTION 2: concurrency
// NEED:   Cap in-flight requests so the database pool is never oversubscribed.
// READ:   https://docs.rs/tower/0.5.3/tower/limit/index.html
// ASK:    How does this cap relate to the pool size?
// DONE:   A load test shows queued, not failed, requests at the cap.
// ============================================================
// your code here
