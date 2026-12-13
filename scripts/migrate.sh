#!/usr/bin/env bash
# migrate.sh
# Module: M4
# Purpose: apply db/migrations/*.sql in order, exactly once each
# Rule: write every section yourself. Use detect_engine / detect_compose from engine.sh
#       so the script works with both Podman and Docker.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=engine.sh
source "$ROOT/scripts/engine.sh"


# ============================================================
# [M4] SECTION 1: migration table
# NEED:   Make sure public.schema_migrations exists before anything else (ops schema is not created until 0002).
# READ:   https://www.postgresql.org/docs/18/sql-createtable.html
# ASK:    Why put schema_migrations in public (or bootstrap it before 0002) and why must this step be idempotent?
# DONE:   The table exists after the first run.
# ============================================================
"$ROOT/scripts/psql.sh" -v ON_ERROR_STOP=1 -c "
  CREATE TABLE IF NOT EXISTS public.schema_migrations (
    filename   text PRIMARY KEY,
    applied_at timestamptz NOT NULL DEFAULT now()
  );
"

# ============================================================
# [M4] SECTION 2: apply in order
# NEED:   For each .sql file in db/migrations/ (name order) not yet recorded, apply it in one transaction and record it. Stop on the first error.
#         (Only move a template from db/migrations_todo/ into db/migrations/ once you have written it!)
# READ:   https://www.postgresql.org/docs/18/app-psql.html (ON_ERROR_STOP, --single-transaction)
# ASK:    What happens to a half-applied migration?
#         Which statements can't run inside a transaction?
# DONE:   A failing migration stops the script and leaves no partial change.
# ============================================================
applied=0
skipped=0

shopt -s nullglob
for file in "$ROOT/db/migrations"/*.sql; do
  name="$(basename "$file")"
  already="$("$ROOT/scripts/psql.sh" -tA -v ON_ERROR_STOP=1 \
    -c "SELECT 1 FROM public.schema_migrations WHERE filename = '$name';")"
  if [[ "$already" == "1" ]]; then
    echo "skip:  $name"
    skipped=$((skipped + 1))
    continue
  fi

  echo "apply: $name"
  {
    cat "$file"
    printf "\nINSERT INTO public.schema_migrations (filename) VALUES ('%s');\n" "$name"
  } | "$ROOT/scripts/psql.sh" -v ON_ERROR_STOP=1 --single-transaction
  applied=$((applied + 1))
done

# ============================================================
# [M4] SECTION 3: report
# NEED:   Print which files were applied and which were already recorded.
# READ:   your own design
# ASK:    What would a teammate need to see in the output?
# DONE:   Running `make migrate` twice applies nothing the second time.
# ============================================================
echo "Migrations complete: applied=$applied skipped=$skipped"
