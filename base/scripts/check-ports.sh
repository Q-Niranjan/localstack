#!/usr/bin/env bash
# Fail if this stack's host ports collide with another localstack stack.
# Shared Postgres/Redis ports live in localstack/base/config/config.json.
# usage: check-ports.sh <stack-root>
set -euo pipefail

STACK_ROOT="${1:-}"
if [ -z "$STACK_ROOT" ]; then
  echo "usage: check-ports.sh <stack-root>" >&2
  exit 1
fi
if [ ! -f "${STACK_ROOT}/config/base-docker.json" ] && [ ! -f "${STACK_ROOT}/config/config.json" ]; then
  echo "usage: check-ports.sh <stack-root>" >&2
  exit 1
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "[localstack] jq is required" >&2
  exit 1
fi

STACK_ROOT="$(cd "$STACK_ROOT" && pwd)"
STACK_NAME="$(basename "$STACK_ROOT")"
if [ "$STACK_NAME" = "base" ]; then
  LOCALSTACK_HOME="$(cd "${STACK_ROOT}/.." && pwd)"
  BASE_JSON="${STACK_ROOT}/config/config.json"
  INFRA_JSON="$BASE_JSON"
else
  LOCALSTACK_HOME="$(cd "${STACK_ROOT}/.." && pwd)"
  BASE_JSON="${STACK_ROOT}/config/base-docker.json"
  INFRA_JSON="${LOCALSTACK_HOME}/base/config/config.json"
fi

port_lines() {
  jq -r '.ports | to_entries[] | select(.key | startswith("_") | not) | select(.key != "postgres" and .key != "redis") | "\(.key)=\(.value)"' "$1"
}

if [ "$STACK_NAME" = "base" ]; then
  port_lines() {
    jq -r '.ports | to_entries[] | select(.key | startswith("_") | not) | "\(.key)=\(.value)"' "$1"
  }
fi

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

if [ "$STACK_NAME" != "base" ] && [ -f "$INFRA_JSON" ]; then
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

PROJECT_NAME="$(jq -r '.projectName' "$BASE_JSON")"
BASE_PROJECT="$(jq -r '.projectName' "$INFRA_JSON")"

port_listening() {
  local port=$1
  ss -ltnH 2>/dev/null | awk '{ print $4 }' | grep -Eq "[:.]${port}$"
}

port_owner() {
  local port=$1
  docker ps --format '{{.Names}} {{.Ports}}' | awk -v p=":${port}->" 'index($0, p) { print $1; exit }'
}

owned_by_localstack() {
  local name=$1
  [ -n "$name" ] || return 1
  case "$name" in
    "${PROJECT_NAME}"-*|openg2p-base-*) return 0 ;;
  esac
  docker inspect -f '{{ index .Config.Labels "com.docker.compose.project" }}' "$name" 2>/dev/null \
    | grep -Eq "^(${PROJECT_NAME}|${BASE_PROJECT})$"
}

busy=""
check_busy_port() {
  local port=$1 label=$2 owner
  port_listening "$port" || return 0
  owner="$(port_owner "$port" || true)"
  if owned_by_localstack "$owner"; then
    return 0
  fi
  if [ -n "$owner" ]; then
    busy="${busy}  ${STACK_NAME} ${label} port ${port} is already in use by ${owner}"$'\n'
  else
    busy="${busy}  ${STACK_NAME} ${label} port ${port} is already in use"$'\n'
  fi
}

while IFS= read -r line; do
  [ -n "$line" ] || continue
  check_busy_port "${line#*=}" "${line%%=*}"
done < <(port_lines "$BASE_JSON")

if [ -f "$INFRA_JSON" ]; then
  check_busy_port "$(jq -r '.ports.postgres' "$INFRA_JSON")" "postgres"
  check_busy_port "$(jq -r '.ports.redis' "$INFRA_JSON")" "redis"
fi

if [ -n "$busy" ]; then
  echo "[${STACK_NAME}] host ports are already in use:" >&2
  printf '%s' "$busy" >&2
  exit 1
fi

echo "all the ports are available"
