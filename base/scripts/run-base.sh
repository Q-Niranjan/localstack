#!/usr/bin/env bash
# Shared Postgres and Redis. Product stacks call this from ./run-stack.sh up.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib.sh
source "${ROOT}/scripts/lib.sh"

usage() {
  cat <<EOF
usage: $(basename "$0") {up|down|reset|status|help}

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
    check_images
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
  help|-h|--help) usage ;;
  *) echo "unknown: $cmd" >&2; usage >&2; exit 1 ;;
esac
