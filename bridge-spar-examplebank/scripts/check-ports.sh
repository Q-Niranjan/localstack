#!/usr/bin/env bash
# Fail if Bridge/SPAR host ports overlap registry or PBMS host ports.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/load-compose-env.sh
source "${ROOT}/scripts/load-compose-env.sh"
load_compose_env

stack_ports="${POSTGRES_HOST_PORT} ${PORT_REDIS} ${PORT_BRIDGE_API} ${PORT_EXAMPLE_BANK} ${PORT_SPAR_MAPPER} ${PORT_SPAR_BENE}"

dupes="$(printf '%s\n' ${stack_ports} | sort | uniq -d)"
if [ -n "$dupes" ]; then
  echo "[bridge-spar] duplicate host ports in this stack: ${dupes}" >&2
  exit 1
fi

check_other() {
  local label=$1 json=$2
  local other_ports overlap="" port hit
  if [ ! -f "$json" ]; then
    echo "[bridge-spar] ${label} config not found; skipped ${label} port check"
    return 0
  fi
  other_ports="$(jq -r '.ports | to_entries[] | select(.key | startswith("_") | not) | "\(.key)=\(.value)"' "$json")"
  for port in ${stack_ports}; do
    hit="$(printf '%s\n' "$other_ports" | awk -F= -v p="$port" '$2 == p { print $1 }')"
    if [ -n "$hit" ]; then
      overlap="${overlap}  Bridge/SPAR port ${port} collides with ${label} ${hit}"$'\n'
    fi
  done
  if [ -n "$overlap" ]; then
    echo "[bridge-spar] host ports collide with ${label}:" >&2
    printf '%s' "$overlap" >&2
    return 1
  fi
}

check_other registry "${ROOT}/../registry/config/base-docker.json"
check_other pbms "${ROOT}/../pbms/config/base-docker.json"

echo "[bridge-spar] host ports are unique vs registry and PBMS: postgres=${POSTGRES_HOST_PORT} redis=${PORT_REDIS} bridge=${PORT_BRIDGE_API} example-bank=${PORT_EXAMPLE_BANK} spar-mapper=${PORT_SPAR_MAPPER} spar-bene=${PORT_SPAR_BENE}"
