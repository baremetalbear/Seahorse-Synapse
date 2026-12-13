//! PROVIDED module list. seahorse-core holds everything that is not HTTP:
//! configuration, types, errors, the embedder, SQL loading and database calls.
//! Each module file has sections for you to write.

pub mod config; // R3
pub mod db; // R5
pub mod embed; // R5
pub mod error; // R4
pub mod gate; // R7
pub mod jobs; // R7
pub mod learnings; // R8
pub mod outcomes; // R8
pub mod recall; // R6
pub mod retain; // R7
pub mod sql; // R5
pub mod types; // R4
