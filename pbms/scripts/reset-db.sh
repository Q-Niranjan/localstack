#!/usr/bin/env bash
# Drop PBMS databases and flush Redis DB 1. Shared Postgres and Redis stay up.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/load-compose-env.sh
source "${ROOT}/scripts/load-compose-env.sh"
load_compose_env

if ! postgres_running; then
  echo "[pbms] shared Postgres is not running; skip database reset"
  exit 0
fi

drop_pg_db "${DB_NAME_PBMS}"
drop_pg_db "${DB_NAME_BGTASK}"
drop_pg_role "${DB_USER_PBMS}"
flush_redis_db "${REDIS_DB}"
echo "[pbms] databases and Redis DB flushed"
