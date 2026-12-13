// crates/seahorse-core/src/types.rs
// Module: R4
// Purpose: request and response types that match the API contract
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R4] SECTION 1: memory kinds and outcomes
// NEED:   Enums for kind (learning, episode) and outcome result (success, failure) that serialize to the contract's lowercase strings.
// READ:   https://serde.rs/enum-representations.html
//         docs/04-api-contract.md
// ASK:    How do you make serde write "learning" and not "Learning"?
// DONE:   A round-trip test serializes and parses each value.
// ============================================================
// your code here

// ============================================================
// [R4] SECTION 2: recall types
// NEED:   The recall request (question, k, kinds, as_of) and response (lookup_id, results with memory_id, kind, body, domain, context_refs, score, found_by, evidence).
// READ:   docs/04-api-contract.md: POST /v1/recall
//         https://serde.rs/attributes.html
// ASK:    Where do you enforce k between 1 and 50, and the question length?
//         How does an optional field stay out of the JSON when it is empty?
// DONE:   Serializing the contract's example response gives the same JSON.
// ============================================================
// your code here

// ============================================================
// [R4] SECTION 3: retain, outcome and learning types
// NEED:   The retain request and job status, the outcome request, and the learning response.
// READ:   docs/04-api-contract.md
// ASK:    Which fields are required, and how does a missing one become a 400?
// DONE:   Tests parse the contract's examples.
// ============================================================
// your code here
