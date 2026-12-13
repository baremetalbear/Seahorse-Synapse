#!/usr/bin/env bash
# test.sh
# Module: M4
# Purpose: run every SQL test in db/tests/*.sql (Phase 1) and optionally Rust tests (Phase 2)
# Rule: write every section yourself. Use detect_engine / detect_compose from engine.sh
#       so the script works with both Podman and Docker.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=engine.sh
source "$ROOT/scripts/engine.sh"


# ============================================================
# [M4] SECTION 1: SQL tests
# NEED:   Run db/tests/*.sql in order. Any failed assertion must fail the script.
# READ:   https://www.postgresql.org/docs/18/plpgsql-errors-and-messages.html (RAISE, ASSERT)
# ASK:    How does a DO block report failure to psql?
# DONE:   A deliberately broken test makes `make test` fail.
# ============================================================
shopt -s nullglob
ran=0
for file in "$ROOT/db/tests"/*.sql; do
  name="$(basename "$file")"
  echo "test:  $name"
  "$ROOT/scripts/psql.sh" -v ON_ERROR_STOP=1 < "$file"
  ran=$((ran + 1))
done
echo "SQL tests passed ($ran files)."

# ============================================================
# [R3+] SECTION 2: Rust tests (optional in Phase 1)
# NEED:   In Phase 2, run `cargo test --workspace` inside api/ if requested or when Rust tests are active.
# READ:   https://doc.rust-lang.org/cargo/commands/cargo-test.html
# ASK:    How do you keep Phase 1 `make test` fast and SQL-only until Phase 2 starts?
# DONE:   `make test` runs all SQL tests cleanly in Phase 1.
# ============================================================
if [[ "${RUN_RUST_TESTS:-0}" == "1" ]]; then
  (cd "$ROOT/api" && cargo test --workspace)
fi
