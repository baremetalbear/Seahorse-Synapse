// crates/seahorse-api/src/auth.rs
// Module: R9
// Purpose: who is calling, and which domains they may use
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R9] SECTION 1: bearer extractor
// NEED:   An extractor that reads Authorization: Bearer, looks up the caller, and rejects with 401.
// READ:   https://docs.rs/axum/0.8.9/axum/extract/trait.FromRequestParts.html
//         docs/04-api-contract.md: Identity and domains
// ASK:    Why FromRequestParts and not FromRequest?
//         What must never be logged from this header?
// DONE:   tests/auth.rs missing-token case passes.
// ============================================================
// your code here

// ============================================================
// [R9] SECTION 2: dev tokens
// NEED:   Load the dev tokens file at start-up and map a token to a caller and domain names, then to domain ids.
// READ:   api/dev-tokens.example.json
//         https://docs.rs/serde_json/1.0.154/serde_json/
// ASK:    Where are domain names turned into ids, and when is that list refreshed?
// DONE:   tests/auth.rs domain case passes.
// ============================================================
// your code here

// ============================================================
// [R9] SECTION 3: Entra ID (later)
// NEED:   Validate a Microsoft Entra ID token instead of dev tokens. Record the decision first.
// READ:   https://learn.microsoft.com/en-us/entra/identity-platform/access-tokens
//         notes/decisions/
// ASK:    Which claims identify the caller, and where do domains come from?
// DONE:   A decision record exists before any code.
// ============================================================
// your code here
