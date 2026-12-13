#!/usr/bin/env bash
# down.sh
# Module: M0
# Purpose: stop the stack but keep the data volume
# Rule: write every section yourself. Use detect_engine / detect_compose from engine.sh
#       so the script works with both Podman and Docker.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=engine.sh
source "$ROOT/scripts/engine.sh"


# ============================================================
# [M0] SECTION 1: stop
# NEED:   Stop and remove the containers, keep the volume.
# READ:   https://docs.docker.com/compose/ (down)
# ASK:    Which flag would also delete the volume, and why must this script not use it?
# DONE:   Data is still there after down then up.
# ============================================================
cd "$ROOT"
read -ra COMPOSE <<< "$(detect_compose)"

"${COMPOSE[@]}" down
