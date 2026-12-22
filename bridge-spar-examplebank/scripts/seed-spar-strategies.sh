#!/usr/bin/env bash
# Insert SPAR strategy rows after the SPAR APIs have migrated.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/load-compose-env.sh
source "${ROOT}/scripts/load-compose-env.sh"
load_compose_env

compose() {
  docker compose -f "${ROOT}/docker/compose.yaml" "$@"
}

sql="${ROOT}/docker/spar-strategies.sql"
if [ ! -f "$sql" ]; then
  echo "[spar-seed] missing ${sql}" >&2
  exit 1
fi

echo "[spar-seed] waiting for SPAR strategy table ..."
i=0
until compose exec -T -e PGPASSWORD="${SPAR_DB_PASSWORD}" postgres \
  psql -U "${DB_USER_SPAR}" -d "${DB_NAME_SPAR}" -tAc \
  "SELECT to_regclass('public.strategy')" 2>/dev/null | grep -q strategy; do
  i=$((i + 1))
  if [ "$i" -ge 40 ]; then
    echo "[spar-seed] timed out waiting for SPAR strategy table" >&2
    exit 1
  fi
  sleep 3
done

echo "[spar-seed] applying SPAR strategies ..."
compose exec -T -e PGPASSWORD="${SPAR_DB_PASSWORD}" postgres \
  psql -U "${DB_USER_SPAR}" -d "${DB_NAME_SPAR}" -v ON_ERROR_STOP=1 < "$sql"

count="$(compose exec -T -e PGPASSWORD="${SPAR_DB_PASSWORD}" postgres \
  psql -U "${DB_USER_SPAR}" -d "${DB_NAME_SPAR}" -tAc \
  "SELECT COUNT(*) FROM strategy WHERE active = true;" | tr -d '[:space:]')"
echo "[spar-seed] SPAR has ${count} active strategies"
