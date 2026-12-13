// crates/seahorse-api/tests/mcp.rs
// Module: R12, R13
// Purpose: MCP tools
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// Each case starts ignored so the workspace compiles. Remove #[ignore] when you write it.
// Async tests need #[tokio::test] instead of #[test].

// ============================================================
// [R12, R13] SECTION 1: lists_four_tools
// NEED:   The server lists recall, retain_run, record_outcome and get_learning.
// READ:   https://docs.rs/rmcp/3.12.1/rmcp/
// ASK:    How does a test act as an MCP client?
// DONE:   Passes.
// ============================================================
// your code here

#[test]
#[ignore = "not written yet (R12, R13)"]
fn lists_four_tools() {}

// ============================================================
// [R12, R13] SECTION 2: recall_tool_matches_http
// NEED:   The recall tool returns the same results as POST /v1/recall for the same question.
// READ:   docs/04-api-contract.md
// ASK:    Why should both paths share one core function?
// DONE:   Passes.
// ============================================================
// your code here

#[test]
#[ignore = "not written yet (R12, R13)"]
fn recall_tool_matches_http() {}

// ============================================================
// [R12, R13] SECTION 3: streamable_http_requires_token
// NEED:   Over Streamable HTTP at /mcp, a tool call without a token gets 401, and with a token it lists the four tools.
// READ:   docs/04-api-contract.md: MCP tools
// ASK:    Which part of your router applies auth to /mcp?
// DONE:   Passes.
// ============================================================
// your code here

#[test]
#[ignore = "not written yet (R12, R13)"]
fn streamable_http_requires_token() {}
