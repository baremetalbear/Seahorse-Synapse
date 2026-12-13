#!/usr/bin/env bash
# up.sh
# Module: M0
# Purpose: start the database and wait until it accepts connections
# Rule: write every section yourself. Use detect_engine / detect_compose from engine.sh
#       so the script works with both Podman and Docker.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=engine.sh
source "$ROOT/scripts/engine.sh"


# ============================================================
# [M0] SECTION 1: start the stack
# NEED:   Start the compose stack in the background with the detected compose tool.
# READ:   https://docs.docker.com/compose/ (up, detached)
# ASK:    Why use detect_compose instead of typing docker compose?
# DONE:   `make up` returns and the container is running.
# ============================================================
cd "$ROOT"
set -a
# shellcheck source=../.env
source "$ROOT/.env"
set +a

ENGINE="$(detect_engine)"
read -ra COMPOSE <<< "$(detect_compose)"

"${COMPOSE[@]}" up -d

# ============================================================
# [M0] SECTION 2: wait for ready
# NEED:   Wait until the server accepts connections, with a timeout.
# READ:   https://www.postgresql.org/docs/18/app-pg-isready.html
# ASK:    What should happen if it never becomes ready?
# DONE:   `make up && make psql` works without a sleep.
# ============================================================
for i in $(seq 1 30); do
  if "$ENGINE" exec seahorse-db pg_isready -U "$POSTGRES_USER" -d "$POSTGRES_DB" >/dev/null 2>&1; then
    echo "seahorse-db is ready."
    exit 0
  fi
  sleep 2
done

echo "seahorse-db did not become ready within 60s." >&2
exit 1
