#!/usr/bin/env bash
# Fail if PBMS host ports overlap registry host ports.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/load-compose-env.sh
source "${ROOT}/scripts/load-compose-env.sh"
load_compose_env

registry_json="${ROOT}/../registry/config/base-docker.json"
pbms_ports="${POSTGRES_HOST_PORT} ${PORT_REDIS} ${PORT_ODOO} ${PORT_STAFF_API}"

dupes="$(printf '%s\n' ${pbms_ports} | sort | uniq -d)"
if [ -n "$dupes" ]; then
  echo "[pbms] duplicate host ports in PBMS config: ${dupes}" >&2
  exit 1
fi

if [ ! -f "$registry_json" ]; then
  echo "[pbms] registry config not found; skipped registry port check"
  exit 0
fi

registry_ports="$(jq -r '.ports | to_entries[] | "\(.key)=\(.value)"' "$registry_json")"
overlap=""
for port in ${pbms_ports}; do
  hit="$(printf '%s\n' "$registry_ports" | awk -F= -v p="$port" '$2 == p { print $1 }')"
  if [ -n "$hit" ]; then
    overlap="${overlap}  PBMS port ${port} collides with registry ${hit}"$'\n'
  fi
done

if [ -n "$overlap" ]; then
  echo "[pbms] host ports collide with registry:" >&2
  printf '%s' "$overlap" >&2
  exit 1
fi

echo "[pbms] host ports are unique vs registry: postgres=${POSTGRES_HOST_PORT} redis=${PORT_REDIS} odoo=${PORT_ODOO} staff-api=${PORT_STAFF_API}"
