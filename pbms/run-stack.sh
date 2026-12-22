#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/load-compose-env.sh
source "${ROOT}/scripts/load-compose-env.sh"

usage() {
  cat <<EOF
usage: $(basename "$0") {up|down|reset|status|logs|seed|check-images|check-ports|urls|help}

Config (edit these):
  config/base-docker.json    images, ports, secrets, registry DSN, docker|local|false
  config/odoo-seed.json      Odoo bootstrap modules, admin login, PBMS groups

  services.optional.<name> = "docker" | "local" | false
  Missing images are pulled on ./run-stack.sh up
  ./run-stack.sh up
EOF
}

# Services whose container should be waited on (mode docker only).
docker_services() {
  local s mode
  for s in "$@"; do
    mode="$(service_mode "$s")"
    if [ "$mode" = "docker" ]; then
      printf '%s\n' "$s"
    fi
  done
}

# COMPOSE_PROFILES (enabled services from config/base-docker.json → services)
# is exported by load_compose_env.
compose() {
  docker compose -f "${ROOT}/docker/compose.yaml" "$@"
}

check_images() {
  local missing_list="" label ref svc

  consider() {
    local label=$1 svc=$2 ref=$3
    if [ "$(service_mode "$svc")" != "docker" ]; then
      return 0
    fi
    ensure_image "$label" "$ref" || true
  }

  append_missing() {
    missing_list="${missing_list}  - ${1}: ${2}"$'\n'
  }

  ensure_image() {
    label=$1 ref=$2
    if [ -z "$ref" ] || [ "$ref" = null ]; then
      append_missing "$label" '(not resolved)'
      return 1
    fi
    if docker image inspect "$ref" >/dev/null 2>&1; then
      return 0
    fi
    echo "[check-images] pulling ${label}: ${ref}" >&2
    if ! docker pull "$ref" >&2; then
      append_missing "$label" "$ref"
      return 1
    fi
    if docker image inspect "$ref" >/dev/null 2>&1; then
      return 0
    fi
    append_missing "$label" "$ref"
    return 1
  }

  consider postgres postgres "${POSTGRES_IMAGE}"
  consider redis redis "${REDIS_IMAGE}"
  consider odoo odoo "${DOCKER_IMAGE_ODOO}"
  consider staff-api staff-api "${DOCKER_IMAGE_STAFF_API}"
  if [ "$(service_mode celery-worker)" = "docker" ] || [ "$(service_mode celery-beat)" = "docker" ]; then
    ensure_image celery "${DOCKER_IMAGE_CELERY}" || true
  fi

  if [ -z "$missing_list" ]; then
    echo "[check-images] all PBMS images present"
    return 0
  fi
  local count
  count=$(printf '%s' "$missing_list" | grep -c '^' || true)
  echo "[check-images] missing ${count} image(s):" >&2
  printf '%s' "$missing_list" >&2
  echo >&2
  echo "Pull failed. Check the image names in config/base-docker.json." >&2
  return 1
}

service_on() {
  local mode
  mode="$(service_mode "$1")"
  [ "$mode" = "docker" ] || [ "$mode" = "local" ]
}

print_section() {
  printf '\n'
  printf '  %s\n' "$1"
  printf '  ─────────────────────────────────────────────────────────────────────────\n'
}

print_stack_urls() {
  printf '\n'
  printf '╭──────────────────────────────────────────────────────────────────────────╮\n'
  printf '│                          OpenG2P PBMS STACK                             │\n'
  printf '│                              READY ✓                                    │\n'
  printf '╰──────────────────────────────────────────────────────────────────────────╯\n'

  print_section "INFRASTRUCTURE"
  printf '  SERVICE       PORT       URL / ENDPOINT\n'
  printf '  postgres      %-10s localhost:%s\n' "${POSTGRES_HOST_PORT}" "${POSTGRES_HOST_PORT}"
  printf '  redis         %-10s localhost:%s\n' "${PORT_REDIS}" "${PORT_REDIS}"

  if service_on odoo || service_on staff-api; then
    print_section "PBMS"
    printf '  SERVICE                  PORT       URL / API DOCS\n'
    if service_on odoo; then
      printf '  odoo                     %-10s http://localhost:%s\n' "${PORT_ODOO}" "${PORT_ODOO}"
    fi
    if service_on staff-api; then
      printf '  staff-api                %-10s http://localhost:%s/docs\n' "${PORT_STAFF_API}" "${PORT_STAFF_API}"
    fi
  fi

  print_section "BACKGROUND WORKERS & SEED SERVICES"
  printf '  SERVICE                  TYPE\n'
  printf '  seed                     SEED\n'
  if service_on celery-worker; then
    printf '  celery-worker            WORKER\n'
  fi
  if service_on celery-beat; then
    printf '  celery-beat              SCHEDULER\n'
  fi

  print_section "CONNECTIONS"
  printf '  SERVICE                  URL / ENDPOINT\n'
  printf '  registry db              %s:%s/%s\n' "${REGISTRY_DB_HOST}" "${REGISTRY_DB_PORT}" "${REGISTRY_DB_NAME}"
  printf '  bridge api               %s\n' "${BRIDGE_API_URL}"

  print_section "DEFAULT CREDENTIALS"
  printf '  SERVICE                  USER                         PASSWORD\n'
  printf '  postgres                 %-28s %s\n' "postgres" "${POSTGRES_PASSWORD}"
  printf '  pbms db                  %-28s %s\n' "${DB_USER_PBMS}" "${PBMS_DB_PASSWORD}"
  if service_on odoo; then
    printf '  odoo                     %-28s %s\n' "${ODOO_ADMIN_LOGIN}" "${ODOO_ADMIN_PASSWORD}"
  fi

  print_section "COMMANDS"
  printf '  ./run-stack.sh status       Check service status\n'
  printf '  ./run-stack.sh logs [svc]   View service logs\n'
  printf '  ./run-stack.sh urls         Display service URLs\n'
  printf '  ./run-stack.sh seed         Run PBMS seed\n'
  printf '  ./run-stack.sh down         Stop local stack\n'

  printf '\n'
  printf '╰──────────────────────────────────────────────────────────────────────────╯\n'
  printf '\n'
}

cmd="${1:-help}"
shift || true

case "$cmd" in
  up|down|reset|status|logs|seed|check-images|check-ports) load_compose_env || exit 1 ;;
esac

case "$cmd" in
  check-images)
    check_images
    ;;
  check-ports)
    bash "${ROOT}/scripts/check-ports.sh"
    ;;
  urls)
    load_compose_env || exit 1
    print_stack_urls
    ;;
  up)
    bash "${ROOT}/scripts/check-ports.sh"
    if ! check_images; then
      echo "[run-stack] pull missing images (see check-images output)" >&2
      exit 1
    fi
    compose up -d "$@"
    if [ "$(service_mode odoo)" = "docker" ] || [ "$(service_mode staff-api)" = "docker" ]; then
      bash "${ROOT}/scripts/seed.sh"
    fi
    print_stack_urls
    ;;
  # '*' = every profile, so services since switched off are stopped too.
  down)
    COMPOSE_PROFILES='*' compose down --remove-orphans "$@"
    ;;
  reset)
    COMPOSE_PROFILES='*' compose down -v --remove-orphans "$@"
    ;;
  status) compose ps "$@" ;;
  logs)
    [ $# -eq 0 ] && compose logs -f --tail=100 || compose logs -f --tail=100 "$@"
    ;;
  seed)
    bash "${ROOT}/scripts/seed.sh"
    ;;
  help|-h|--help) usage ;;
  *) echo "unknown: $cmd" >&2; usage >&2; exit 1 ;;
esac
