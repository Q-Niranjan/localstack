#!/usr/bin/env bash
# Create PBMS databases and users on the shared Postgres if missing.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/load-compose-env.sh
source "${ROOT}/scripts/load-compose-env.sh"
load_compose_env
ensure_base

ensure_pg_role "${DB_USER_PBMS}" "${PBMS_DB_PASSWORD}" "CREATEDB"
ensure_pg_db "${DB_NAME_PBMS}" "${DB_USER_PBMS}"
ensure_pg_db "${DB_NAME_BGTASK}" postgres
echo "[pbms] databases ready"
