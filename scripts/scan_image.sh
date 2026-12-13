#!/usr/bin/env bash
# scan_image.sh
# Module: M14
# Purpose: check the pinned image before it goes to Nexus
# Rule: write every section yourself. Use detect_engine / detect_compose from engine.sh
#       so the script works with both Podman and Docker.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=engine.sh
source "$ROOT/scripts/engine.sh"


# ============================================================
# [M14] SECTION 1: no build tools
# NEED:   Fail if compilers, cargo or rustc exist in the final image.
# READ:   https://docs.docker.com/build/building/multi-stage/
# ASK:    Which commands prove absence, not just presence?
# DONE:   The pinned image passes, and the dev image fails if it carries build tools.
# ============================================================
IMAGE="${1:-seahorse-pg:pinned}"
ENGINE="$(detect_engine)"

echo "=== Scanning image: $IMAGE (engine: $ENGINE) ==="

# 1. Fail if any compiler or build toolchain exists in the final runtime image.
for tool in gcc cc clang make git cargo rustc flex bison; do
  if "$ENGINE" run --rm --entrypoint /bin/sh "$IMAGE" -c "command -v $tool >/dev/null 2>&1"; then
    echo "FAIL: build tool '$tool' found in $IMAGE!" >&2
    exit 1
  fi
done
echo "PASS: zero compilers or build tools found in $IMAGE."

# ============================================================
# [M14] SECTION 2: versions report
# NEED:   Print PostgreSQL and every extension version, to attach to the scan request.
# READ:   https://www.postgresql.org/docs/18/view-pg-available-extensions.html
# ASK:    Which versions must match Azure, and which can't?
# DONE:   The report matches notes/decisions/.
# ============================================================
echo "=== PostgreSQL & Extension Versions Report ==="
"$ENGINE" run --rm --entrypoint /bin/sh "$IMAGE" -c '
  postgres --version
  for f in /usr/share/postgresql/18/extension/vector.control \
           /usr/share/postgresql/18/extension/age.control \
           /usr/share/postgresql/18/extension/pg_cron.control \
           /usr/share/postgresql/18/extension/pgaudit.control \
           /usr/share/postgresql/18/extension/pg_trgm.control \
           /usr/share/postgresql/18/extension/btree_gist.control \
           /usr/share/postgresql/18/extension/btree_gin.control \
           /usr/share/postgresql/18/extension/pg_stat_statements.control; do
    name="$(basename "$f" .control)"
    ver="$(grep -E "^default_version" "$f" | cut -d"'\''" -f2)"
    printf "  %-20s %s\n" "$name" "$ver"
  done
'

# ============================================================
# [M14] SECTION 3: local scan
# NEED:   Run the vulnerability scanner your platform team uses, if available locally.
# READ:   ask the platform team which scanner Nexus uses
# ASK:    What will you do with each finding?
# DONE:   Each finding has a written disposition.
# ============================================================
if command -v trivy >/dev/null 2>&1; then
  echo "=== Running local Trivy scan (fails on HIGH/CRITICAL findings) ==="
  trivy image --exit-code 1 --severity HIGH,CRITICAL "$IMAGE"
  echo "scan_image.sh: PASS (hygiene + local Trivy HIGH/CRITICAL clean for $IMAGE)"
else
  echo "NOTE: trivy not installed locally; vulnerability scan was NOT executed."
  echo "      Attach the versions report above to your Nexus IQ scan before production sign-off."
  echo "scan_image.sh: PASS (image hygiene only — CVE scan not run for $IMAGE)"
fi
