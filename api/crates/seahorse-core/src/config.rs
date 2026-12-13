// crates/seahorse-core/src/config.rs
// Module: R3
// Purpose: read settings from the environment, once, at start-up
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R3] SECTION 1: settings struct
// NEED:   One struct with every setting the API and worker need: bind address, database URLs, embedder kind and dimension, dev tokens file.
// READ:   https://doc.rust-lang.org/book/ch05-00-structs.html
//         .env.example in the repo root
// ASK:    Which settings does only the API need, and which only the worker?
//         Should a missing setting fail at start-up or at first use?
// DONE:   A unit test shows a clear error naming the missing variable.
// ============================================================
// your code here

// ============================================================
// [R3] SECTION 2: loading
// NEED:   Read the variables with std::env, parse numbers and addresses, and return a Result.
// READ:   https://doc.rust-lang.org/std/env/fn.var.html
//         https://doc.rust-lang.org/book/ch09-02-recoverable-errors-with-result.html
// ASK:    Why return Result instead of panicking here?
// DONE:   Both binaries start with a filled .env and stop with a clear message without one.
// ============================================================
// your code here
