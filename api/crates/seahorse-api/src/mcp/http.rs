// crates/seahorse-api/src/mcp/http.rs
// Module: R13
// Purpose: the same tools over Streamable HTTP at /mcp
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R13] SECTION 1: mount
// NEED:   Mount rmcp's Streamable HTTP service on the axum router at /mcp, behind the same auth and limits.
// READ:   https://docs.rs/rmcp/3.12.1/rmcp/
//         https://github.com/modelcontextprotocol/rust-sdk (StreamableHttpService)
// ASK:    How does the auth extractor's caller reach the tool handlers?
//         What changes behind a proxy with idle timeouts?
// DONE:   tests/mcp.rs streamable_http_requires_token passes.
// ============================================================
// your code here
