// crates/seahorse-api/src/mcp/tools.rs
// Module: R12
// Purpose: the four MCP tools, served over stdio first
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R12] SECTION 1: tool server
// NEED:   A server type whose methods are the tools recall, retain_run, record_outcome and get_learning, each calling the same core functions as HTTP.
// READ:   https://docs.rs/rmcp/3.12.1/rmcp/
//         https://github.com/modelcontextprotocol/rust-sdk
//         docs/04-api-contract.md: MCP tools
// ASK:    Which rmcp macros declare tools in the pinned version?
//         How is each tool's input schema produced?
// DONE:   An MCP inspector lists four tools with schemas.
// ============================================================
// your code here

// ============================================================
// [R12] SECTION 2: stdio transport
// NEED:   Serve the tools over stdio; read the caller's token from the environment. How the process is told to run in stdio mode (an argument or a separate binary) is your decision.
// READ:   https://docs.rs/rmcp/3.12.1/rmcp/
//         https://modelcontextprotocol.io/specification/versioning
// ASK:    Why must nothing else write to stdout in this mode?
//         Which protocol revision does the pinned rmcp implement?
// DONE:   Claude Code, configured with this command, can call recall.
// ============================================================
// your code here
