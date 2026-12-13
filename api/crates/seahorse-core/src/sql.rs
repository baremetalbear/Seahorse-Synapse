// crates/seahorse-core/src/sql.rs
// Module: R5
// Purpose: load the SQL files from db/queries unchanged
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R5] SECTION 1: embedding the files
// NEED:   One constant per SQL file the service uses, loaded at compile time from ../../../../db/queries/.
// READ:   https://doc.rust-lang.org/std/macro.include_str.html
//         docs/04-api-contract.md: SQL files
// ASK:    Compile-time include or read at start-up? What happens when a file changes?
//         Why keep the SQL outside the Rust code at all?
// DONE:   A unit test checks every constant is non-empty and contains $1.
// ============================================================
// your code here
