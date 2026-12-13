// crates/seahorse-core/tests/db_scope.rs
// Module: R5
// Purpose: the domain-scoped transaction really scopes
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// Each case starts ignored so the workspace compiles. Remove #[ignore] when you write it.
// Async tests need #[tokio::test] instead of #[test].

// ============================================================
// [R5] SECTION 1: no_setting_no_rows
// NEED:   A transaction without the setting sees no memory rows.
// READ:   docs/03-design.md: Security
// ASK:    Which role does the test connect as?
// DONE:   Passes.
// ============================================================
// your code here

#[test]
#[ignore = "not written yet (R5)"]
fn no_setting_no_rows() {}

// ============================================================
// [R5] SECTION 2: domain_two_sees_no_domain_one
// NEED:   With domain 2 set, domain 1 rows are invisible.
// READ:   https://docs.rs/sqlx/0.9.1/sqlx/
// ASK:    Did you insert domain 1 rows first, as a role that can?
// DONE:   Passes.
// ============================================================
// your code here

#[test]
#[ignore = "not written yet (R5)"]
fn domain_two_sees_no_domain_one() {}

// ============================================================
// [R5] SECTION 3: setting_does_not_leak
// NEED:   After commit, the next transaction on the same connection has no setting.
// READ:   https://www.postgresql.org/docs/18/functions-admin.html
// ASK:    Why does this matter for a pool?
// DONE:   Passes.
// ============================================================
// your code here

#[test]
#[ignore = "not written yet (R5)"]
fn setting_does_not_leak() {}
