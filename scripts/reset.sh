#!/usr/bin/env bash
# reset.sh
# Module: M0
# Purpose: wipe the database completely and start fresh
# Rule: write every section yourself. Use detect_engine / detect_compose from engine.sh
#       so the script works with both Podman and Docker.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=engine.sh
source "$ROOT/scripts/engine.sh"


# ============================================================
# [M0] SECTION 1: confirm and wipe
# NEED:   Ask for confirmation, then remove containers and the data volume.
# READ:   https://docs.docker.com/compose/ (down, volumes)
# ASK:    How do you stop this running by accident in a script?
# DONE:   After reset, 00_bootstrap.sql runs again.
# ============================================================
cd "$ROOT"
read -ra COMPOSE <<< "$(detect_compose)"

if [[ "${FORCE:-0}" != "1" ]]; then
  if [[ ! -t 0 ]]; then
    echo "Refusing to reset non-interactively without FORCE=1." >&2
    exit 1
  fi
  read -r -p "This deletes all Seahorse DB data. Continue? [y/N] " reply
  if [[ ! "$reply" =~ ^[Yy]$ ]]; then
    echo "Aborted."
    exit 0
  fi
fi

"${COMPOSE[@]}" down -v

# ============================================================
# [M0] SECTION 2: start again
# NEED:   Start again and wait until ready.
# READ:   your up.sh
# ASK:    Can you reuse up.sh instead of repeating it?
# DONE:   `make reset` ends with a ready, empty database.
# ============================================================
exec "$ROOT/scripts/up.sh"
