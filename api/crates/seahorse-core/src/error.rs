// crates/seahorse-core/src/error.rs
// Module: R4
// Purpose: the core error type: one enum for everything that can go wrong below HTTP
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R4] SECTION 1: error enum
// NEED:   Variants for: not found, forbidden domain, invalid input, gate rejection (with reasons), conflict, database, configuration.
// READ:   https://docs.rs/thiserror/2.0.21/thiserror/
//         https://doc.rust-lang.org/book/ch09-00-error-handling.html
// ASK:    Which variants map to which HTTP status in the contract's error table?
//         Why must a database error message never reach the caller as-is?
// DONE:   Each variant has a test that checks its Display text.
// ============================================================
// your code here

// ============================================================
// [R4] SECTION 2: from sqlx errors
// NEED:   Convert sqlx errors into your enum, turning row-not-found and unique or exclusion violations into the right variant.
// READ:   https://docs.rs/sqlx/0.9.1/sqlx/enum.Error.html
//         https://www.postgresql.org/docs/18/errcodes-appendix.html
// ASK:    Which SQLSTATE codes mean unique violation and exclusion violation?
// DONE:   A test that inserts a duplicate gets your conflict variant.
// ============================================================
// your code here
