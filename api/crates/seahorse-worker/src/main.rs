// crates/seahorse-worker/src/main.rs
// Module: R7
// Purpose: start the worker: settings, logging, pool, job loop, shutdown
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R7] SECTION 1: start
// NEED:   An async main that loads settings, initializes logging and connects as the worker role.
// READ:   https://docs.rs/tokio/1.54.1/tokio/attr.main.html
//         docs/04-api-contract.md: Roles
// ASK:    Why a separate role from the API?
// DONE:   cargo run -p seahorse-worker starts and logs.
// ============================================================
// your code here

// ============================================================
// [R7] SECTION 2: shutdown
// NEED:   On Ctrl-C or SIGTERM, finish the current job and stop claiming new ones.
// READ:   https://docs.rs/tokio/1.54.1/tokio/signal/index.html
//         https://tokio.rs/tokio/topics/shutdown
// ASK:    What happens to a job that is half done when the process stops?
// DONE:   Stopping mid-job leaves no partial write.
// ============================================================
// your code here

mod worker;

fn main() {
    // Replace this with your async main (section 1).
    eprintln!("seahorse-worker: not written yet (R7)");
    std::process::exit(1);
}
