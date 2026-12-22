#!/usr/bin/env bash
# Create registry databases and users on the shared Postgres if missing.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/load-compose-env.sh
source "${ROOT}/scripts/load-compose-env.sh"
load_compose_env
ensure_base

pw="${POSTGRES_PASSWORD}"
ensure_pg_role "${DB_USER_KEYCLOAK}" "$pw"
ensure_pg_db "${DB_NAME_KEYCLOAK}" "${DB_USER_KEYCLOAK}"
ensure_pg_role "${DB_USER_IAM}" "$pw"
ensure_pg_db "${DB_NAME_IAM}" "${DB_USER_IAM}"
ensure_pg_role "${DB_USER_MASTER_DATA}" "$pw"
ensure_pg_db "${DB_NAME_MASTER_DATA}" "${DB_USER_MASTER_DATA}"
ensure_pg_ext "${DB_NAME_MASTER_DATA}"
ensure_pg_role "${DB_USER_AWE}" "$pw"
ensure_pg_db "${DB_NAME_AWE}" "${DB_USER_AWE}"
ensure_pg_ext "${DB_NAME_AWE}"
ensure_pg_role "${DB_USER_REGISTRY}" "$pw"
ensure_pg_db "${DB_NAME_REGISTRY}" "${DB_USER_REGISTRY}"
ensure_pg_ext "${DB_NAME_REGISTRY}"
ensure_pg_role "${DB_USER_IDGEN}" "$pw"
ensure_pg_db "${DB_NAME_IDGEN}" "${DB_USER_IDGEN}"
ensure_pg_role "${DB_USER_PM}" "$pw"
ensure_pg_db "${DB_NAME_PM}" "${DB_USER_PM}"
ensure_pg_role "${DB_USER_CONSENT}" "$pw"
ensure_pg_db "${DB_NAME_CONSENT}" "${DB_USER_CONSENT}"
echo "[registry] databases ready"
