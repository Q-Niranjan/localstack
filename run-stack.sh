#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/load-compose-env.sh
source "${ROOT}/scripts/load-compose-env.sh"

usage() {
  cat <<EOF
usage: $(basename "$0") {up|down|reset|status|logs|seed|check-images|urls|help} [reference|farmer|nsr]

Config (edit these):
  config/base-docker.json        images, ports, secrets
  config/extension-docker.json   extension profile (active + profiles)
  config/iam-seed.json           IAM RBAC
  config/master-data-seed.json   Master Data country pack (geo, code lists, samples)
  config/keycloak-seed.json      Keycloak realm

  echo '127.0.0.1 keycloak' | sudo tee -a /etc/hosts
EOF
}

# COMPOSE_PROFILES (enabled services from config/base-docker.json → services)
# is exported by load_compose_env.
compose() {
  docker compose -f "${ROOT}/docker/compose.yaml" "$@"
}

cmd="${1:-help}"
shift || true

EXT=""
if [ $# -gt 0 ] && [[ "${1:-}" =~ ^(reference|farmer|nsr)$ ]]; then
  EXT="$1"
  shift || true
fi

case "$cmd" in
  up|down|reset|status|logs|seed|check-images) load_compose_env "$EXT" || exit 1 ;;
esac

case "$cmd" in
  check-images)
    "${ROOT}/scripts/check-images.sh"
    ;;
  urls)
    load_compose_env "$EXT" || exit 1
    "${ROOT}/scripts/print-stack-urls.sh"
    ;;
  up)
    if ! "${ROOT}/scripts/check-images.sh"; then
      echo "[run-stack] pull or build missing images (see check-images output)" >&2
      exit 1
    fi
    compose pull staff-api partner-api celery-worker db-seed staff-ui 2>/dev/null || true
    compose up -d "$@"
    compose wait iam-seed master-data-seed db-seed
    "${ROOT}/scripts/print-stack-urls.sh"
    ;;
  # '*' = every profile, so services since switched off are stopped too.
  down) COMPOSE_PROFILES='*' compose down --remove-orphans "$@" ;;
  reset) COMPOSE_PROFILES='*' compose down -v --remove-orphans "$@" ;;
  status) compose ps "$@" ;;
  logs)
    [ $# -eq 0 ] && compose logs -f --tail=100 || compose logs -f --tail=100 "$@"
    ;;
  seed)
    compose up -d --force-recreate --no-deps iam-seed master-data-seed db-seed
    compose wait iam-seed master-data-seed db-seed
    ;;
  help|-h|--help) usage ;;
  *) echo "unknown: $cmd" >&2; usage >&2; exit 1 ;;
esac