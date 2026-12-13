// crates/seahorse-core/src/retain.rs
// Module: R7
// Purpose: the retain pipeline the worker runs for one job
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R7] SECTION 1: pipeline
// NEED:   Gate, normalize, hash, embed, then run retain_run.sql in one domain-scoped transaction.
// READ:   docs/03-design.md: Retain
//         db/queries/retain_run.sql (your SQL)
// ASK:    Which step can fail after a partial write, and why can't it here?
//         Where does the near-repeat link get decided?
// DONE:   seahorse-api/tests/retain.rs passes: one episode, one outcome, one outbox row per run.
// ============================================================
// your code here

// ============================================================
// [R7] SECTION 2: normalize and hash
// NEED:   Normalize body text consistently (trim, collapse whitespace, Unicode NFC) and compute SHA-256.
// READ:   https://docs.rs/sha2/0.11.3/sha2/
// ASK:    What breaks if normalization changes after memories are already stored?
// DONE:   Unit test proves two spacings of the same text produce the same hash.
// ============================================================
// your code here
