#!/usr/bin/env bash
# Point Odoo at the PBMS staff API and G2P Bridge API.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/load-compose-env.sh
source "${ROOT}/scripts/load-compose-env.sh"
load_compose_env

compose() {
  docker compose -f "${ROOT}/docker/compose.yaml" "$@"
}

psql_db() {
  compose exec -T -e PGPASSWORD="${POSTGRES_PASSWORD}" postgres \
    psql -U postgres -d "${DB_NAME_PBMS}" -v ON_ERROR_STOP=1 "$@"
}

if ! psql_db -tAc "SELECT 1 FROM information_schema.tables WHERE table_name='ir_config_parameter'" | grep -q 1; then
  echo "[pbms-urls] Odoo is not initialized yet" >&2
  exit 1
fi

set_param() {
  local key="$1" value="$2"
  psql_db -c "DELETE FROM ir_config_parameter WHERE key = '${key}';" >/dev/null
  psql_db -c "INSERT INTO ir_config_parameter (key, value, create_uid, write_uid, create_date, write_date)
              VALUES ('${key}', '${value}', 1, 1, NOW() AT TIME ZONE 'UTC', NOW() AT TIME ZONE 'UTC');" >/dev/null
  echo "[pbms-urls] ${key}=${value}"
}

set_param "g2p_pbms.staff_portal_api_url" "${STAFF_API_URL_FROM_ODOO}"
set_param "g2p_pbms.g2p_bridge_api_url" "${BRIDGE_API_URL}"
