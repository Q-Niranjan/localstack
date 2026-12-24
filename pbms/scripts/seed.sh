#!/usr/bin/env bash
# First-boot PBMS seed:
#   1. wait for Odoo bootstrap (modules from config/odoo-seed.json)
#   2. grant admin PBMS groups
#   3. migrate bgtaskdb
#   4. write staff API and Bridge URLs into Odoo
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$(cd "${ROOT}/../base" && pwd)"
export LOCALSTACK_STACK_NAME=pbms
# shellcheck source=scripts/load-compose-env.sh
source "${ROOT}/scripts/load-compose-env.sh"
load_compose_env

if [ "$(service_mode odoo)" = "docker" ]; then
  bash "${BASE}/scripts/wait-http.sh" "http://localhost:${PORT_ODOO}/web/login" 72 5
  bash "${ROOT}/scripts/grant-admin-groups.sh"
  docker compose -f "${ROOT}/docker-compose/compose.yaml" restart odoo
  bash "${BASE}/scripts/wait-http.sh" "http://localhost:${PORT_ODOO}/web/login" 36 5
  bash "${ROOT}/scripts/set-odoo-urls.sh"
else
  echo "[pbms-seed] odoo is $(service_mode odoo); skip Odoo seed"
fi

if [ "$(service_mode staff-api)" = "docker" ]; then
  bash "${BASE}/scripts/wait-http.sh" "http://localhost:${PORT_STAFF_API}/ping" 40 3
  bash "${ROOT}/scripts/migrate-bgtask.sh"
else
  echo "[pbms-seed] staff-api is $(service_mode staff-api); skip bg-task migrate"
fi

echo "[pbms-seed] done"
