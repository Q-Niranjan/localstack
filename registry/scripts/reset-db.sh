#!/usr/bin/env bash
# Drop registry databases and flush Redis DB 0. Shared Postgres and Redis stay up.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/load-compose-env.sh
source "${ROOT}/scripts/load-compose-env.sh"
load_compose_env

if ! postgres_running; then
  echo "[registry] shared Postgres is not running; skip database reset"
  exit 0
fi

drop_pg_db "${DB_NAME_KEYCLOAK}"
drop_pg_db "${DB_NAME_IAM}"
drop_pg_db "${DB_NAME_MASTER_DATA}"
drop_pg_db "${DB_NAME_AWE}"
drop_pg_db "${DB_NAME_REGISTRY}"
drop_pg_db "${DB_NAME_IDGEN}"
drop_pg_db "${DB_NAME_PM}"
drop_pg_db "${DB_NAME_CONSENT}"
drop_pg_role "${DB_USER_KEYCLOAK}"
drop_pg_role "${DB_USER_IAM}"
drop_pg_role "${DB_USER_MASTER_DATA}"
drop_pg_role "${DB_USER_AWE}"
drop_pg_role "${DB_USER_REGISTRY}"
drop_pg_role "${DB_USER_IDGEN}"
drop_pg_role "${DB_USER_PM}"
drop_pg_role "${DB_USER_CONSENT}"
flush_redis_db "$(jq -r '.redisDb.registry' "${ROOT}/../base/config/config.json")"
echo "[registry] databases and Redis DB flushed"
