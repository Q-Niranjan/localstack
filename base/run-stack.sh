#!/usr/bin/env bash
# Shared Postgres and Redis. Product stacks call this from ./run-stack.sh up.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "${ROOT}/scripts/lib.sh"

usage() {
  cat <<EOF
usage: $(basename "$0") {up|down|reset|status|logs|check-ports|help}

Config (edit these):
  config/config.json         shared ports, images, Redis DB indexes

Starts the shared Postgres and Redis used by registry, PBMS, and Bridge/SPAR.
Product reset drops only that product's databases. base reset deletes the shared volume.
EOF
}

load_base_env

compose() {
  docker compose -p "${BASE_PROJECT_NAME}" -f "${ROOT}/docker-compose/compose.yaml" "$@"
}

wait_healthy() {
  local svc=$1 attempts=${2:-40}
  local i=0
  until [ "$(compose ps --format '{{.Health}}' "$svc" 2>/dev/null || true)" = "healthy" ]; do
    i=$((i + 1))
    if [ "$i" -ge "$attempts" ]; then
      echo "[base] timed out waiting for ${svc}" >&2
      compose ps >&2 || true
      exit 1
    fi
    sleep 2
  done
}

check_images() {
  check_images_begin
  ensure_image postgres "${POSTGRES_IMAGE}" || true
  ensure_image redis "${REDIS_IMAGE}" || true
  check_images_end "base Postgres and Redis images present" \
    "Pull failed. Check image names in localstack/base/config/config.json."
}

cmd="${1:-help}"
shift || true

case "$cmd" in
  up)
    bash "${ROOT}/scripts/check-ports.sh" "${ROOT}"
    check_images
    busy=""
    for port_label in "postgres:${POSTGRES_HOST_PORT}" "redis:${PORT_REDIS}"; do
      label="${port_label%%:*}"
      port="${port_label#*:}"
      if ss -ltnH 2>/dev/null | awk '{ print $4 }' | grep -Eq "[:.]${port}$"; then
        owner="$(docker ps --format '{{.Names}} {{.Ports}}' | awk -v p=":${port}->" 'index($0, p) { print $1; exit }')"
        if [ "$owner" != "openg2p-base-${label}" ]; then
          if [ -n "$owner" ]; then
            busy="${busy}  base ${label} port ${port} is already in use by ${owner}"$'\n'
          else
            busy="${busy}  base ${label} port ${port} is already in use"$'\n'
          fi
        fi
      fi
    done
    if [ -n "$busy" ]; then
      echo "[base] host ports are already in use:" >&2
      printf '%s' "$busy" >&2
      exit 1
    fi
    compose up -d
    wait_healthy postgres
    wait_healthy redis
    echo "[base] postgres localhost:${POSTGRES_HOST_PORT}  redis localhost:${PORT_REDIS}"
    ;;
  down)
    compose stop "$@"
    ;;
  reset)
    echo "[base] reset deletes the shared Postgres volume for every product." >&2
    compose down -v --remove-orphans "$@"
    ;;
  status)
    compose ps "$@"
    ;;
  logs)
    [ $# -eq 0 ] && compose logs -f --tail=100 || compose logs -f --tail=100 "$@"
    ;;
  check-ports)
    bash "${ROOT}/scripts/check-ports.sh" "${ROOT}"
    ;;
  help|-h|--help) usage ;;
  *) echo "unknown: $cmd" >&2; usage >&2; exit 1 ;;
esac
