#!/usr/bin/env bash
# Fail if this stack's host ports collide with another localstack stack.
# Shared Postgres/Redis ports live in localstack/base/config/config.json.
# usage: check-ports.sh <stack-root>
set -euo pipefail

STACK_ROOT="${1:-}"
if [ -z "$STACK_ROOT" ] || [ ! -f "${STACK_ROOT}/config/base-docker.json" ]; then
  echo "usage: check-ports.sh <stack-root>" >&2
  exit 1
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "[localstack] jq is required" >&2
  exit 1
fi

STACK_ROOT="$(cd "$STACK_ROOT" && pwd)"
STACK_NAME="$(basename "$STACK_ROOT")"
LOCALSTACK_HOME="$(cd "${STACK_ROOT}/.." && pwd)"
BASE_JSON="${STACK_ROOT}/config/base-docker.json"
INFRA_JSON="${LOCALSTACK_HOME}/base/config/config.json"

port_lines() {
  jq -r '.ports | to_entries[] | select(.key | startswith("_") | not) | select(.key != "postgres" and .key != "redis") | "\(.key)=\(.value)"' "$1"
}

stack_ports="$(port_lines "$BASE_JSON" | awk -F= '{ print $2 }')"

dupes="$(printf '%s\n' ${stack_ports} | sort | uniq -d)"
if [ -n "$dupes" ]; then
  echo "[${STACK_NAME}] duplicate host ports in this stack: ${dupes}" >&2
  exit 1
fi

overlap=""
check_against() {
  local other_name=$1 other_json=$2
  local other_ports port hit
  other_ports="$(port_lines "$other_json")"
  for port in ${stack_ports}; do
    hit="$(printf '%s\n' "$other_ports" | awk -F= -v p="$port" '$2 == p { print $1 }')"
    if [ -n "$hit" ]; then
      overlap="${overlap}  ${STACK_NAME} port ${port} collides with ${other_name} ${hit}"$'\n'
    fi
  done
}

if [ -f "$INFRA_JSON" ]; then
  infra_ports="$(jq -r '.ports | to_entries[] | "\(.key)=\(.value)"' "$INFRA_JSON")"
  for port in ${stack_ports}; do
    hit="$(printf '%s\n' "$infra_ports" | awk -F= -v p="$port" '$2 == p { print $1 }')"
    if [ -n "$hit" ]; then
      overlap="${overlap}  ${STACK_NAME} port ${port} collides with base ${hit}"$'\n'
    fi
  done
fi

for json in "${LOCALSTACK_HOME}"/*/config/base-docker.json; do
  [ -f "$json" ] || continue
  other_root="$(cd "$(dirname "$json")/.." && pwd)"
  [ "$other_root" = "$STACK_ROOT" ] && continue
  check_against "$(basename "$other_root")" "$json"
done

if [ -n "$overlap" ]; then
  echo "[${STACK_NAME}] host ports collide with another localstack stack:" >&2
  printf '%s' "$overlap" >&2
  exit 1
fi

echo "[${STACK_NAME}] host ports are unique vs other localstack stacks: $(printf '%s' "${stack_ports}" | paste -sd' ' -)"
