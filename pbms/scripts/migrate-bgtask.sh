#!/usr/bin/env bash
# Create/upgrade bgtaskdb tables. The staff-api image also migrates on start.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/load-compose-env.sh
source "${ROOT}/scripts/load-compose-env.sh"
load_compose_env

compose() {
  docker compose -f "${ROOT}/docker-compose/compose.yaml" "$@"
}

if [ "$(service_mode staff-api)" != "docker" ]; then
  echo "[pbms-migrate] staff-api is not docker; migrate from the host process." >&2
  exit 1
fi

echo "[pbms-migrate] migrating ${DB_NAME_BGTASK} ..."
compose exec -T staff-api python3 -m openg2p_pbms_staff_portal_api.main migrate
echo "[pbms-migrate] done"
