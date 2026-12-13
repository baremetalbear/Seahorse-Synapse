// crates/seahorse-core/src/db.rs
// Module: R5
// Purpose: connection pools and the domain-scoped transaction
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R5] SECTION 1: pool
// NEED:   Create a PgPool from a URL with explicit size and timeouts.
// READ:   https://docs.rs/sqlx/0.9.1/sqlx/postgres/type.PgPoolOptions.html
//         https://docs.rs/sqlx/0.9.1/sqlx/
// ASK:    How many connections for the API and for the worker, and why not more?
//         Behind a transaction-mode pooler such as PgBouncer, which session features break?
// DONE:   The API's /readyz uses it.
// ============================================================
// your code here

// ============================================================
// [R5] SECTION 2: domain-scoped transaction
// NEED:   Begin a transaction and set seahorse.domains for that transaction only, with set_config(..., true).
// READ:   https://docs.rs/sqlx/0.9.1/sqlx/struct.Transaction.html
//         https://www.postgresql.org/docs/18/functions-admin.html (set_config)
//         docs/04-api-contract.md: One transaction per request
// ASK:    Why set_config and not SET LOCAL?
//         What happens to the setting if the transaction rolls back?
//         Where do the domain ids come from?
// DONE:   crates/seahorse-core/tests/db_scope.rs passes: domain 2 sees no domain 1 rows.
// ============================================================
// your code here
