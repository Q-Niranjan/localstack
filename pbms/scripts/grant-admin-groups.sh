#!/usr/bin/env bash
# Give Odoo admin the PBMS application groups.
# Installing g2p_pbms does not grant them, so the PBMS app stays hidden.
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
    psql -U postgres -d "${DB_NAME_PBMS}" "$@"
}

if ! psql_db -tAc "SELECT 1 FROM ir_module_module WHERE name='g2p_pbms' AND state='installed'" 2>/dev/null | grep -q 1; then
  echo "[pbms-groups] g2p_pbms is not installed in ${DB_NAME_PBMS}; nothing to grant."
  exit 0
fi

values=""
IFS=',' read -r -a xmlids <<< "${PBMS_ADMIN_GROUPS}"
for x in "${xmlids[@]}"; do
  x="$(echo "$x" | tr -d '[:space:]')"
  [ -z "$x" ] && continue
  values="${values:+${values},}('${x%%.*}','${x#*.}')"
done

granted="$(psql_db -tAc "
WITH wanted(module, name) AS (VALUES ${values}),
ins AS (
  INSERT INTO res_groups_users_rel (gid, uid)
  SELECT d.res_id, u.id
  FROM wanted w
  JOIN ir_model_data d ON d.module = w.module AND d.name = w.name AND d.model = 'res.groups'
  JOIN res_users u ON u.login = '${ODOO_ADMIN_LOGIN}'
  ON CONFLICT DO NOTHING
  RETURNING 1
)
SELECT count(*) FROM ins;" | tr -d '[:space:]')"

echo "[pbms-groups] granted ${granted} new PBMS group membership(s) to '${ODOO_ADMIN_LOGIN}'"
