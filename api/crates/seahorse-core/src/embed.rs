// crates/seahorse-core/src/embed.rs
// Module: R5
// Purpose: turn text into vectors: the fake embedder now, the approved model later
// Rule: write every section yourself. Ask the tutor for hints, not answers.

// ============================================================
// [R5] SECTION 1: embedder trait
// NEED:   A trait with one async-friendly method that embeds a batch of texts, so the API and worker don't care which embedder runs.
// READ:   https://doc.rust-lang.org/book/ch10-02-traits.html
//         https://doc.rust-lang.org/reference/items/traits.html
// ASK:    Async fn in a trait, or return a boxed future? What does each cost?
//         Why does the dimension belong to the embedder?
// DONE:   The API compiles against the trait, not a concrete type.
// ============================================================
// your code here

// ============================================================
// [R5] SECTION 2: Ollama embedder + deterministic fake stub
// NEED:   Implement an OllamaEmbedder calling POST {OLLAMA_URL}/api/embed via reqwest,
//         plus a deterministic FakeEmbedder (SHA-256 algorithm in docs/04-api-contract.md) for offline unit tests.
// READ:   https://docs.ollama.com/api
//         docs/04-api-contract.md: Fake embedder
//         https://docs.rs/sha2/0.11.3/sha2/
// ASK:    How do you write i as a 4-byte big-endian integer?
//         Why normalize the vector?
// DONE:   crates/seahorse-core/tests/fake_embedder.rs passes, and OllamaEmbedder returns a vector of SEAHORSE_EMBED_DIM floats.
// ============================================================
// your code here
