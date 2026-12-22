#!/usr/bin/env bash
# Drop Bridge/SPAR/example bank databases and flush Redis DBs 2 and 3.
# Shared Postgres and Redis stay up.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/load-compose-env.sh
source "${ROOT}/scripts/load-compose-env.sh"
load_compose_env

if ! postgres_running; then
  echo "[bridge-spar] shared Postgres is not running; skip database reset"
  exit 0
fi

drop_pg_db "${DB_NAME_BRIDGE}"
drop_pg_db "${DB_NAME_EXAMPLE_BANK}"
drop_pg_db "${DB_NAME_SPAR}"
drop_pg_role "${DB_USER_BRIDGE}"
drop_pg_role "${DB_USER_SPAR}"
flush_redis_db "${BRIDGE_REDIS_DB}"
flush_redis_db "${EXAMPLE_BANK_REDIS_DB}"
echo "[bridge-spar] databases and Redis DBs flushed"
