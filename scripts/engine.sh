#!/usr/bin/env bash
# PROVIDED. Picks the container engine and compose tool.
# Use: source scripts/engine.sh, then call detect_engine or detect_compose.
# Override: ENGINE=docker or ENGINE=podman.
set -euo pipefail

detect_engine() {
  if [[ -n "${ENGINE:-}" ]]; then echo "$ENGINE"; return 0; fi
  if command -v podman >/dev/null 2>&1; then echo podman; return 0; fi
  if command -v docker >/dev/null 2>&1; then echo docker; return 0; fi
  echo "No container engine found. Install Podman or Docker." >&2
  return 1
}

detect_compose() {
  local engine
  engine="$(detect_engine)"
  if [[ "$engine" == "podman" ]]; then
    if podman compose version >/dev/null 2>&1; then echo "podman compose"; return 0; fi
    if command -v podman-compose >/dev/null 2>&1; then echo "podman-compose"; return 0; fi
  else
    if docker compose version >/dev/null 2>&1; then echo "docker compose"; return 0; fi
  fi
  echo "No compose tool found for $engine." >&2
  return 1
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  echo "engine:  $(detect_engine)"
  echo "compose: $(detect_compose)"
fi
