#!/usr/bin/env bash
# Create Bridge, SPAR, and example bank databases on the shared Postgres if missing.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/load-compose-env.sh
source "${ROOT}/scripts/load-compose-env.sh"
load_compose_env
ensure_base

ensure_pg_role "${DB_USER_BRIDGE}" "${BRIDGE_DB_PASSWORD}" "CREATEDB"
ensure_pg_db "${DB_NAME_BRIDGE}" "${DB_USER_BRIDGE}"
ensure_pg_db "${DB_NAME_EXAMPLE_BANK}" "${DB_USER_BRIDGE}"
ensure_pg_role "${DB_USER_SPAR}" "${SPAR_DB_PASSWORD}" "CREATEDB"
ensure_pg_db "${DB_NAME_SPAR}" "${DB_USER_SPAR}"
echo "[bridge-spar] databases ready"
