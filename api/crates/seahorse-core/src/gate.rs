// crates/seahorse-core/src/gate.rs
// Module: R7
// Purpose: the deterministic quality gate (layer 1 of the design's gate)
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R7] SECTION 1: checks
// NEED:   Return the reasons a candidate fails layer 1 exactly as the design lists them: empty body, length out of bounds, a domain the caller may not write, no source_ref, and relative time words with no absolute date (reason relative_time).
// READ:   docs/03-design.md: Retain, Quality gate (layer 1)
// ASK:    Which reason names do you use besides relative_time, and where are they written down?
// DONE:   Unit tests cover each reason, and a clean candidate passes.
// ============================================================
// your code here

// ============================================================
// [R7] SECTION 2: verdict row
// NEED:   Record every verdict in ops.retain_gate_result with the candidate hash, never the text.
// READ:   docs/03-design.md: Quality gate, Logging
// ASK:    Why store the hash and not the rejected text?
// DONE:   A rejected candidate leaves one verdict row and no memory row.
// ============================================================
// your code here
