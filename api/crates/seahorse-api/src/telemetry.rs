// crates/seahorse-api/src/telemetry.rs
// Module: R10
// Purpose: structured logs and traces
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R10] SECTION 1: logging
// NEED:   Initialize tracing-subscriber with an env filter (RUST_LOG) and JSON output.
// READ:   https://docs.rs/tracing-subscriber/0.3.23/tracing_subscriber/
//         https://docs.rs/tracing/0.1.44/tracing/
// ASK:    Which fields belong on every request span?
// DONE:   Each request logs one line with method, path, status, duration and request id.
// ============================================================
// your code here

// ============================================================
// [R10] SECTION 2: trace export (later)
// NEED:   Export traces with OpenTelemetry so they reach the team's observability tool.
// READ:   https://opentelemetry.io/docs/languages/rust/
// ASK:    Which data must be redacted before export?
// DONE:   A decision record names the exporter and endpoint.
// ============================================================
// your code here
