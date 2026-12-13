#!/usr/bin/env bash
# psql.sh
# Module: M0
# Purpose: open psql inside the running container
# Rule: write every section yourself. Use detect_engine / detect_compose from engine.sh
#       so the script works with both Podman and Docker.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=engine.sh
source "$ROOT/scripts/engine.sh"


# ============================================================
# [M0] SECTION 1: connect
# NEED:   Run psql inside the container as the user and database from .env. Pass any extra arguments through.
# READ:   https://www.postgresql.org/docs/18/app-psql.html
# ASK:    Why run psql inside the container instead of installing it locally?
# DONE:   `make psql` opens a prompt, and `./scripts/psql.sh -c 'select 1'` prints 1.
# ============================================================
set -a
# shellcheck source=../.env
source "$ROOT/.env"
set +a

ENGINE="$(detect_engine)"
TTY_FLAGS=(-i)
if [[ -t 0 && -t 1 ]]; then
  TTY_FLAGS=(-it)
fi

exec "$ENGINE" exec "${TTY_FLAGS[@]}" seahorse-db \
  psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" "$@"
