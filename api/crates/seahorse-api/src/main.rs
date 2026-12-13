// crates/seahorse-api/src/main.rs
// Module: R3
// Purpose: start the server: settings, logging, pool, router, graceful shutdown
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R3] SECTION 1: runtime and settings
// NEED:   An async main on the Tokio runtime that loads settings and initializes logging first.
// READ:   https://docs.rs/tokio/1.54.1/tokio/attr.main.html
//         https://tokio.rs/tokio/tutorial/hello-tokio
// ASK:    What does #[tokio::main] expand to?
// DONE:   cargo run -p seahorse-api starts and logs its bind address.
// ============================================================
// your code here

// ============================================================
// [R3] SECTION 2: serve
// NEED:   Bind a TcpListener on the configured address and serve the router.
// READ:   https://docs.rs/axum/0.8.9/axum/fn.serve.html
//         https://docs.rs/tokio/1.54.1/tokio/net/struct.TcpListener.html
// ASK:    What happens if the port is taken?
// DONE:   curl /healthz returns 200.
// ============================================================
// your code here

// ============================================================
// [R3] SECTION 3: graceful shutdown
// NEED:   Stop accepting new requests on Ctrl-C or SIGTERM and let in-flight requests finish.
// READ:   https://docs.rs/axum/0.8.9/axum/serve/struct.Serve.html (with_graceful_shutdown)
//         https://docs.rs/tokio/1.54.1/tokio/signal/index.html
// ASK:    Why does a container platform send SIGTERM first?
// DONE:   Ctrl-C during a slow request still completes it.
// ============================================================
// your code here

mod app;
mod auth;
mod error;
mod limits;
mod mcp;
mod routes;
mod state;
mod telemetry;

fn main() {
    // Replace this with your async main (section 1).
    eprintln!("seahorse-api: not written yet (R3)");
    std::process::exit(1);
}
